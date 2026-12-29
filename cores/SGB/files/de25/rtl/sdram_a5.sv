// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sdram_a5.sv -- the SGB core's SDRAM controller on the DE25-Nano (de25/NOTES.md, "SDRAM")
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================

`default_nettype none

// Replaces rtl/sdram.sv, whose READ one clock after ACTIVE (11.6 ns) this board's part refuses (it wants 18 ns).
// Mn below is the nth clk edge after the clk_sys edge a request rises on (M0); clk is 4 x clk_sys, one PLL.

module sdram
(
	inout  wire [15:0] SDRAM_DQ,
	output reg  [12:0] SDRAM_A,
	output reg         SDRAM_DQML,
	output reg         SDRAM_DQMH,
	output reg   [1:0] SDRAM_BA,
	output wire        SDRAM_nCS,
	output reg         SDRAM_nWE,
	output reg         SDRAM_nRAS,
	output reg         SDRAM_nCAS,
	output wire        SDRAM_CLK,
	output wire        SDRAM_CKE,

	input  wire        init,      // high: hold and re-run the power-up sequence (synchronous to clk)
	input  wire        clk,
	input  wire        clk_ph,    // clk at the SDRAM_CLK phase
	input  wire        clk_sys,

	// SNES: SGB BIOS reads (a strobe pair per bus cycle), and every download's writes
	input  wire [24:0] ch0_addr,
	input  wire        ch0_rd,
	input  wire        ch0_wr,
	input  wire        ch0_word,
	input  wire [15:0] ch0_din,
	output wire [15:0] ch0_dout,

	// Game Boy: cartridge ROM reads
	input  wire [24:0] ch1_addr,
	input  wire        ch1_rd,
	output wire  [7:0] ch1_dout
);

assign SDRAM_nCS = 1'b0;
assign SDRAM_CKE = 1'b1;
de25_sdram_clk sdramclk(.clk(clk_ph), .SDRAM_CLK(SDRAM_CLK));

localparam [12:0] MODE = 13'h220; // single-location writes, CL2, burst 1: the DE10's

localparam [2:0] CMD_NOP = 3'b111, CMD_ACTIVE = 3'b011, CMD_READ = 3'b101, CMD_WRITE = 3'b100,
                 CMD_PRECHARGE = 3'b010, CMD_REFRESH = 3'b001, CMD_LOAD_MODE = 3'b000;

// ---- where clk stands in clk_sys: cap is high for the edge M2, dec for M3, upd for M5 (the next cycle's M1)
reg t = 1'b0;
always @(posedge clk_sys) t <= ~t;
reg s1 = 1'b0, s2 = 1'b0, dec = 1'b0, d2 = 1'b0, upd = 1'b0;
wire cap = s1 ^ s2;
always @(posedge clk) begin
	s1 <= t; s2 <= s1; dec <= cap; d2 <= dec; upd <= d2;
end

// ---- requests, taken at M2 only: every path from clk_sys has two clk (SGB_DE25.sdc)
reg         o_rd0 = 1'b0, o_wr0 = 1'b0, o_rd1 = 1'b0;
reg  [24:0] a0 = 25'd0, a1 = 25'd0;
reg  [15:0] d0 = 16'd0;
reg         ds0 = 1'b0, we0 = 1'b0;
reg         p0 = 1'b0, p1 = 1'b0;   // a request waits for its ACTIVE
reg         v0 = 1'b0, v1 = 1'b0;   // ld0/ld1 hold, or will hold, the word at a0/a1
reg         rep0 = 1'b0;            // the request just taken was ch0's second strobe of a cycle

wire e0 = (ch0_rd & ~o_rd0) | (ch0_wr & ~o_wr0);
// a new address under a held strobe is a request too: OAM DMA holds ch1_rd (NOTES.md, "Upstream bugs")
wire e1 = ch1_rd & (~o_rd1 | (ch1_addr != a1));
wire h0 = v0 & (ch0_addr[24:1] == a0[24:1]) & ~ch0_wr;
wire h1 = v1 & (ch1_addr[24:1] == a1[24:1]);

wire go0, go1, go_ref;

always @(posedge clk) begin
	if (go0) p0 <= 1'b0;
	if (go1) p1 <= 1'b0;
	rep0 <= 1'b0;
	if (cap) begin
		o_rd0 <= ch0_rd;
		o_wr0 <= ch0_wr;
		o_rd1 <= ch1_rd;
		if (e1) begin
			a1 <= ch1_addr;
			v1 <= 1'b1;
			if (~h1) p1 <= 1'b1;
		end
		if (e0) begin
			a0  <= ch0_addr;
			d0  <= ch0_word ? ch0_din : {2{ch0_din[7:0]}};
			ds0 <= ch0_word;
			we0 <= ch0_wr;
			v0  <= ~ch0_wr;
			if (ch0_wr) v1 <= 1'b0;
			if (~h0) p0 <= 1'b1;
			rep0 <= h0;
		end
	end
	if (init) {p0, p1, v0, v1} <= 4'd0;
end

// ---- the power-up sequence: 200 us, PRECHARGE ALL, eight REFRESHes, LOAD MODE
reg [14:0] icnt = 15'd0;
reg        ready = 1'b0;
always @(posedge clk) begin
	if (init) begin
		icnt  <= 15'd0;
		ready <= 1'b0;
	end
	else if (~ready) begin
		icnt  <= icnt + 15'd1;
		ready <= (icnt == 15'h4460);
	end
end
wire iseq = ~ready & (icnt[14:7] == 8'h88);

// ---- ACTIVE spacing: 7 clk in one bank and after a write, 3 clk to another bank, 7 clk after REFRESH
reg [2:0] age = 3'd7, rage = 3'd7;
reg [1:0] lba = 2'd0;
reg       lwe = 1'b0;
reg [9:0] rcnt = 10'd0;
wire same_ok = ready & (rage == 3'd7) & (age == 3'd7);
wire diff_ok = ready & (rage == 3'd7) & (age >= 3'd3) & ~lwe;
assign go1 = p1 & (same_ok | (diff_ok & (lba != a1[24:23])));
assign go0 = p0 & ~go1 & (same_ok | (diff_ok & ~we0 & (lba != a0[24:23])));
// one REFRESH per 4.5 us, after a second strobe, when no ch0 request can come for 7 clk; per 7.5 us at any M3
wire rfs_due  = (rcnt >= 10'd384);
wire rfs_late = (rcnt >= 10'd640);
assign go_ref = dec & ~p0 & ~p1 & same_ok & (rfs_late | (rfs_due & rep0));

// ---- ACTIVE at T, READ or WRITE with auto precharge at T+2, the DQ register at T+5, ld0/ld1 at T+6
reg        x1 = 1'b0, x2 = 1'b0;
reg        cwe = 1'b0, cch = 1'b0;
reg  [1:0] cba = 2'd0, cdqm = 2'd0;
reg  [8:0] ccol = 9'd0;
reg  [3:0] f0 = 4'd0, f1 = 4'd0;
reg        busy0 = 1'b0, busy1 = 1'b0;
reg [15:0] dq_out = 16'd0, dq_in = 16'd0;
reg        dq_oe = 1'b0;
assign SDRAM_DQ = dq_oe ? dq_out : 16'hZZZZ;

wire [24:0] ga = go1 ? a1 : a0;

always @(posedge clk) begin
	{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_NOP;
	SDRAM_A <= 13'd0;
	{SDRAM_DQMH, SDRAM_DQML} <= 2'b00;
	dq_oe  <= 1'b0;
	dq_out <= d0;

	if (age  != 3'd7) age  <= age + 3'd1;
	if (rage != 3'd7) rage <= rage + 3'd1;
	if (~&rcnt) rcnt <= rcnt + 10'd1;

	x1 <= go0 | go1;
	x2 <= x1;
	if (go0 | go1) begin
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_ACTIVE;
		SDRAM_BA <= ga[24:23];
		SDRAM_A  <= ga[13:1];
		{SDRAM_DQMH, SDRAM_DQML} <= ga[13:12];
		lba  <= ga[24:23];
		lwe  <= ~go1 & we0;
		age  <= 3'd1;
		cwe  <= ~go1 & we0;
		cch  <= go1;
		cba  <= ga[24:23];
		ccol <= ga[22:14];
		cdqm <= {2{~go1 & we0 & ~ds0}} & {~a0[0], a0[0]};
	end
	if (x2) begin
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= cwe ? CMD_WRITE : CMD_READ;
		SDRAM_BA <= cba;
		SDRAM_A  <= {cdqm, 2'b10, ccol};
		{SDRAM_DQMH, SDRAM_DQML} <= cdqm;
		dq_oe <= cwe;
	end
	if (go_ref) begin
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_REFRESH;
		rage <= 3'd1;
		rcnt <= 10'd0;
	end
	if (iseq) begin
		SDRAM_BA <= 2'b00;
		if (icnt[6:0] == 7'd0) begin
			{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_PRECHARGE;
			SDRAM_A <= 13'h400;
		end
		else if (icnt[2:0] == 3'd0 && icnt[6:3] <= 4'd8)
			{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_REFRESH;
		else if (icnt[6:0] == 7'd80) begin
			{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_LOAD_MODE;
			SDRAM_A <= MODE;
		end
	end

	dq_in <= SDRAM_DQ; // the pins' input register: loads every clock, read only at T+6
	f0 <= {f0[2:0], x2 & ~cwe & ~cch};
	f1 <= {f1[2:0], x2 & ~cwe &  cch};
	if (f0[3]) busy0 <= 1'b0;
	if (f1[3]) busy1 <= 1'b0;
	if (go0 & ~we0) busy0 <= 1'b1;
	if (go1) busy1 <= 1'b1;
	if (init) begin
		{x1, x2, busy0, busy1} <= 4'd0;
		f0 <= 4'd0;
		f1 <= 4'd0;
	end
end

reg [15:0] ld0 = 16'd0, ld1 = 16'd0;
always @(posedge clk) begin
	if (f0[3]) ld0 <= dq_in;
	if (f1[3]) ld1 <= dq_in;
end

// ---- the outputs change at M1 only, so every path to clk_sys has three clk: a read's data at M13, a repeat's at M5
reg [15:0] q0 = 16'd0;
reg  [7:0] q1 = 8'd0;
always @(posedge clk) if (upd) begin
	if (~p0 & ~busy0) q0 <= (~ds0 & a0[0]) ? {ld0[7:0], ld0[15:8]} : ld0;
	if (~p1 & ~busy1) q1 <= a1[0] ? ld1[15:8] : ld1[7:0];
end
assign ch0_dout = q0;
assign ch1_dout = q1;

endmodule

`default_nettype wire
