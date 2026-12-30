// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sdram1_a5.sv -- VDP2's video RAM and the sound RAM on the DE25-Nano's SDRAM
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

// rtl/sdram1.sv's part under MISTER_DE25: the same ports and data in the same dot, inside the on-board chips' limits.
// s is the clock's place in the 16 of a dot, 0 at DOT_CE_R; the schedule is in de25/NOTES.md, "Design"

module sdram1 #(
	parameter integer TV = 15,         // a row of each video bank every 2^TV clocks (0.3 ms: 64 rows in 20 ms)
	parameter integer TS = 13          // a row of the sound RAM every 2^TS (256 rows in 20 ms)
)
(
	inout  wire [15:0] SDRAM_DQ,
	output reg  [12:0] SDRAM_A,
	output wire        SDRAM_DQML,
	output wire        SDRAM_DQMH,
	output reg   [1:0] SDRAM_BA,
	output reg         SDRAM_nCS,      // 0 chip 0, 1 chip 1
	output reg         SDRAM_nWE,
	output reg         SDRAM_nRAS,
	output reg         SDRAM_nCAS,
	output wire        SDRAM_CLK,
	output wire        SDRAM_CKE,

	input  wire        init,           // a fall starts the initialisation again, as upstream
	input  wire        clk,
	input  wire        clk_sdr,        // clk at the SDRAM's phase (de25/rtl/pll.sv)
	input  wire        clk_sys,        // clk / 2, in phase
	input  wire        sync,           // DOT_CE_R (clk_sys)
	input  wire        quiesce,        // from the clock switch: finish and start nothing (any domain)
	output reg         parked,         // nothing pending and every bank closed
	output wire  [2:0] dot_phase,      // clk_sys cycles since DOT_CE_R (clk_sys)

	input  wire [17:1] addr_a0,
	input  wire [16:1] addr_a1,
	input  wire [63:0] din_a,
	input  wire  [7:0] wr_a,
	input  wire        rd_a,
	output wire [31:0] dout_a0,
	output wire [31:0] dout_a1,

	input  wire [17:1] addr_b0,
	input  wire [16:1] addr_b1,
	input  wire [63:0] din_b,
	input  wire  [7:0] wr_b,
	input  wire        rd_b,
	output wire [31:0] dout_b0,
	output wire [31:0] dout_b1,

	input  wire [19:1] ch2addr,
	input  wire [15:0] ch2din,
	input  wire  [1:0] ch2wr,
	input  wire        ch2rd,
	output wire [15:0] ch2dout,
	output wire        ch2rdy
);

localparam [2:0] NOP = 3'b111, ACT = 3'b011, RD = 3'b101, WR = 3'b100, PRE = 3'b010, REF = 3'b001, LMR = 3'b000;
// CAS latency 3, bursts of two, single writes; of the sound RAM's two words the second only keeps the row open for tRAS
localparam [12:0] MODE0 = 13'b000_1_00_011_0_001, MODE1 = MODE0;

// ---- the place in the dot. DOT_CE_R's phase is kept in clk_sys, so that it survives a stop of that clock ----
reg  [2:0] dph = 3'd0;
always @(posedge clk_sys) dph <= sync ? 3'd0 : dph + 3'd1;
assign dot_phase = dph;

reg  [2:0] dph_q = 3'd0;
reg  [3:0] s     = 4'd0;
(* preserve, dont_merge *) reg  [1:0] q_s   = 2'b11;   // each memory its own: the SDC names them
reg        act   = 1'b0;               // new work may start
reg  [5:0] idle  = 6'd0;               // clocks since act fell; 32 end whatever was started
reg        ready = 1'b0;               // initialised
wire       step  = dph != dph_q;       // clk_sys has just made its edge number dph
always @(posedge clk) begin
	dph_q <= dph;
	q_s   <= {q_s[0], quiesce};
	s     <= s + 4'd1;
	idle  <= act ? 6'd0 : idle + {5'd0, ~idle[5]};
	if (step && s != {dph, 1'b1}) begin
		// out of step (after a reset or a clock switch): end what runs, then take the new place
		if (act) act <= 1'b0;
		else if (idle[5]) begin s <= {dph, 1'b0} + 4'd2; if (ready && !q_s[1]) act <= 1'b1; end
	end
	else if (step && !act && idle[5] && ready && !q_s[1]) act <= 1'b1;
	if (q_s[1] || !ready) act <= 1'b0;
	parked <= q_s[1] && idle[5] && !act && ready;
end

// ---- initialisation: 300 us of clock at power-up, then precharge, eight refreshes and the mode, on both chips ----
reg [15:0] ini = 16'd0;                // [15] the wait is over, [9:4] the step, [3:0] 16 clocks a step
reg        init_q = 1'b0;
reg  [2:0] i_cmd = NOP;
reg        i_chip = 1'b0;
always @(posedge clk) begin
	init_q <= init;
	i_cmd  <= NOP;
	i_chip <= ini[4];
	if (init_q && !init && ready) begin ready <= 1'b0; ini <= 16'h8000; end
	else if (!ready) begin
		ini <= ini + 16'd1;
		if (ini[15] && ini[3:0] == 4'd8) case (ini[9:5])
			5'd3:    i_cmd <= PRE;
			5'd4, 5'd5, 5'd6, 5'd7, 5'd8, 5'd9, 5'd10, 5'd11: i_cmd <= REF;
			5'd12:   i_cmd <= LMR;
			default: ;
		endcase
		if (ini[15] && ini[9:0] == {5'd13, 5'd31}) ready <= 1'b1;
	end
end

// ---- refresh: a read of the next row in a side's idle dot; only the rows in use (64 a bank) are kept ----
reg [14:0] tick = 15'd0;
reg  [6:0] owe_a = 7'd0, owe_b = 7'd0;
reg  [8:0] owe_s = 9'd0;
reg  [5:0] row_a = 6'd0, row_b = 6'd0;
reg  [7:0] row_s = 8'd0;
reg        did_a = 1'b0, did_b = 1'b0, did_s = 1'b0;
always @(posedge clk) begin
	tick <= tick + 15'd1;
	owe_a <= owe_a + {6'd0, (&tick[TV-1:0] && !owe_a[6])} - {6'd0, did_a};
	owe_b <= owe_b + {6'd0, (&tick[TV-1:0] && !owe_b[6])} - {6'd0, did_b};
	owe_s <= owe_s + {8'd0, (&tick[TS-1:0] && !owe_s[8])} - {8'd0, did_s};
	if (did_a) row_a <= row_a + 6'd1;
	if (did_b) row_b <= row_b + 6'd1;
	if (did_s) row_s <= row_s + 8'd1;
end

// ---- VDP2's requests, one a dot ----
reg [16:1] ra0, ra1, rb0, rb1;
reg [17:3] wadr;
reg [63:0] wdat;
reg  [7:0] wbe;
reg        wdot = 1'b0, wside = 1'b0;  // a dot with a write; its side
reg        go_a = 1'b0, go_b = 1'b0;   // the side reads
reg        kp_a = 1'b0, kp_b = 1'b0;   // and its data goes to VDP2
wire       wa = |wr_a, wb = |wr_b & ~wa;
always @(posedge clk) begin
	did_a <= 1'b0;
	did_b <= 1'b0;
	if (s == 4'd9) begin
		wdot  <= act & (wa | wb);
		wside <= wb;
		wadr  <= wa ? addr_a0[17:3] : addr_b0[17:3];
		wdat  <= wa ? din_a : din_b;
		wbe   <= wa ? wr_a : wr_b;
		kp_a  <= act & rd_a & ~|wr_a;
		kp_b  <= act & rd_b & ~|wr_b;
		{ra0, ra1, rb0, rb1} <= {addr_a0[16:1], addr_a1[16:1], addr_b0[16:1], addr_b1[16:1]};
		go_a  <= act & ~|wr_a & (rd_a | |owe_a);
		go_b  <= act & ~|wr_b & (rd_b | |owe_b);
		if (!rd_a) begin ra0 <= {row_a, 10'd0}; ra1 <= {row_a, 10'd0}; did_a <= act & ~|wr_a & |owe_a; end
		if (!rd_b) begin rb0 <= {row_b, 10'd0}; rb1 <= {row_b, 10'd0}; did_b <= act & ~|wr_b & |owe_b; end
	end
end

// the reads on their way (below, "the data")
reg [15:0] d0, q_s2, q_wait;
reg        waits = 1'b0;               // a sound word that came before the machine may see it
reg  [5:0] rd_v = 6'd0;
reg  [2:0] rd_d [0:5];

// ---- the sound chip's request: taken on its rise, started at slot 6 ----
reg        srd_q = 1'b0, swr_q = 1'b0, pend = 1'b0, prd = 1'b0;
reg [18:1] padr;
reg [15:0] pdat;
reg  [1:0] pbe;
reg        busy2 = 1'b0;
reg  [2:0] age = 3'd0;                 // clk_sys cycles since the last request
reg        x_rd = 1'b0, x_wr = 1'b0, x_kp = 1'b0;
reg [10:1] x_col;
reg  [1:0] x_ba, x_be;
reg [15:0] x_dat;
wire       srise = (ch2rd & ~srd_q) | (|ch2wr & ~swr_q);
wire       s_ref = ~pend & |owe_s;
wire [18:1] sadr = pend ? padr : {row_s, 10'd0};
always @(posedge clk) begin
	srd_q <= ch2rd;
	swr_q <= |ch2wr;
	did_s <= 1'b0;
	if (s == 4'd6) begin
		x_rd  <= act & (pend ? prd : s_ref);
		x_kp  <= act & pend & prd;
		x_wr  <= act & pend & ~prd;
		x_ba  <= sadr[18:17];
		x_col <= sadr[10:1];
		x_dat <= pdat;
		x_be  <= pbe;
		did_s <= act & s_ref;
		if (act) pend <= 1'b0;
	end
	if (s == 4'd12) begin x_wr <= 1'b0; if (x_wr) busy2 <= 1'b0; end
	if (rd_v[4] && rd_d[4] == 3'd4) busy2 <= 1'b0;
	if (srise) age <= 3'd0; else if (step && !age[2]) age <= age + 3'd1;
	if (srise) begin
		pend <= 1'b1; busy2 <= 1'b1; prd <= ~|ch2wr;
		padr <= ch2addr[18:1]; pdat <= ch2din; pbe <= ch2wr;
	end
	if (!ready) begin pend <= 1'b0; busy2 <= 1'b0; end
end
assign ch2rdy = ~busy2;

// ---- the commands ----
reg  [2:0] c_cmd;
reg        c_chip, c_rd;
reg  [1:0] c_ba;
reg [12:0] c_a;
reg  [2:0] c_dst;                      // 0 a0, 1 a1, 2 b0, 3 b1, 4 sound, 7 a refresh
reg [15:0] c_dq;
reg        c_oe;
// a write dot's reading side is the other one
wire [16:1] r0 = wside ? ra0 : rb0, r1 = wside ? ra1 : rb1;
wire        gr = wside ? go_a : go_b, kr = wside ? kp_a : kp_b;
wire  [1:0] rs = {~wside, 1'b0};
wire  [1:0] wn = s[1:0] + 2'd1;        // word 0 to 3 at slots 15, 16, 17, 18
always @* begin
	c_cmd = NOP; c_chip = 1'b0; c_rd = 1'b0; c_ba = 2'd0; c_a = 13'd0; c_dst = 3'd7; c_dq = 16'd0; c_oe = 1'b0;
	if (!ready) begin
		c_cmd = i_cmd; c_chip = i_chip;
		c_a = (i_cmd == LMR) ? (i_chip ? MODE1 : MODE0) : 13'h0400;
	end
	else case (s)
		4'd10: if (wdot)      begin c_cmd = ACT; c_ba = {wside, wadr[17]}; c_a = {7'd0, wadr[16:11]}; end
		       else if (go_a) begin c_cmd = ACT; c_ba = 2'd0; c_a = {7'd0, ra0[16:11]}; end
		4'd12: if (wdot)      begin if (gr) begin c_cmd = ACT; c_ba = rs; c_a = {7'd0, r0[16:11]}; end end
		       else if (go_a) begin c_cmd = ACT; c_ba = 2'd1; c_a = {7'd0, ra1[16:11]}; end
		4'd14: if (wdot)      begin if (gr) begin c_cmd = ACT; c_ba = rs | 2'd1; c_a = {7'd0, r1[16:11]}; end end
		       else if (go_b) begin c_cmd = ACT; c_ba = 2'd2; c_a = {7'd0, rb0[16:11]}; end
		4'd13: if (!wdot && go_a) begin c_cmd = RD; c_ba = 2'd0; c_a = {3'b001, ra0[10:1]}; c_rd = 1'b1; c_dst = kp_a ? 3'd0 : 3'd7; end
		4'd15, 4'd0, 4'd1, 4'd2:
			if (wdot) begin
				c_cmd = WR; c_ba = {wside, wadr[17]}; c_oe = 1'b1;
				c_a  = {~wbe[{~wn, 1'b0} +: 2], wn == 2'd3, wadr[10:3], wn};
				c_dq = wdat[{~wn, 4'd0} +: 16];
			end
			else if (s == 4'd15 && go_a) begin c_cmd = RD; c_ba = 2'd1; c_a = {3'b001, ra1[10:1]}; c_rd = 1'b1; c_dst = kp_a ? 3'd1 : 3'd7; end
			else if (s == 4'd0  && go_b) begin c_cmd = ACT; c_ba = 2'd3; c_a = {7'd0, rb1[16:11]}; end
			else if (s == 4'd1  && go_b) begin c_cmd = RD; c_ba = 2'd2; c_a = {3'b001, rb0[10:1]}; c_rd = 1'b1; c_dst = kp_b ? 3'd2 : 3'd7; end
		4'd3:  if (wdot) begin if (gr) begin c_cmd = RD; c_ba = rs; c_a = {3'b001, r0[10:1]}; c_rd = 1'b1; c_dst = kr ? {1'b0, rs} : 3'd7; end end
		       else if (go_b) begin c_cmd = RD; c_ba = 2'd3; c_a = {3'b001, rb1[10:1]}; c_rd = 1'b1; c_dst = kp_b ? 3'd3 : 3'd7; end
		4'd5:  if (wdot && gr) begin c_cmd = RD; c_ba = rs | 2'd1; c_a = {3'b001, r1[10:1]}; c_rd = 1'b1; c_dst = kr ? {1'b0, rs | 2'd1} : 3'd7; end
		4'd6:  if (act && (pend | s_ref)) begin c_cmd = ACT; c_chip = 1'b1; c_ba = sadr[18:17]; c_a = {7'd0, sadr[16:11]}; end
		4'd9:  if (x_rd) begin c_cmd = RD; c_chip = 1'b1; c_ba = x_ba; c_a = {3'b001, x_col}; c_rd = 1'b1; c_dst = x_kp ? 3'd4 : 3'd7; end
		4'd11: if (x_wr) begin c_cmd = WR; c_chip = 1'b1; c_ba = x_ba; c_a = {~x_be, 1'b1, x_col}; c_dq = x_dat; c_oe = 1'b1; end
		default: ;
	endcase
end

// the pins: every output from its own register, the data's without a clock enable (it sits in the I/O cell)
reg [15:0] dq_o  = 16'd0;
reg        dq_oe = 1'b0;
initial {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE, SDRAM_nCS, SDRAM_BA, SDRAM_A} = {NOP, 1'b0, 2'd0, 13'd0};
always @(posedge clk) begin
	{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= c_cmd;
	SDRAM_nCS <= c_chip;
	SDRAM_BA  <= c_ba;
	SDRAM_A   <= c_a;
	dq_o      <= c_dq;
	dq_oe     <= c_oe;
end
assign SDRAM_DQ  = dq_oe ? dq_o : 16'hZZZZ;
assign {SDRAM_DQMH, SDRAM_DQML} = SDRAM_A[12:11];
assign SDRAM_CKE = 1'b1;
de25_sdram_clk sdram_clk(.clk(clk_sdr), .SDRAM_CLK(SDRAM_CLK));

// ---- the data: a read at p has its words in d0 at p+4 and p+5 ----
reg [15:0] d1;
reg [31:0] q_v [0:3];
integer k;
initial for (k = 0; k < 6; k = k + 1) rd_d[k] = 3'd7;
always @(posedge clk) begin
	d0   <= SDRAM_DQ;
	d1   <= d0;
	rd_v <= {rd_v[4:0], c_rd};
	rd_d[0] <= c_dst;
	for (k = 1; k < 6; k = k + 1) rd_d[k] <= rd_d[k-1];
	if (rd_v[5] && !rd_d[5][2])        q_v[rd_d[5][1:0]] <= {d1, d0};
	// the SCSP takes a word up to 8 clocks after its next request: that request's word waits, also over a stopped clk_sys
	if (rd_v[4] && rd_d[4] == 3'd4) begin
		if (pend || age[2]) q_s2 <= d0; else begin q_wait <= d0; waits <= 1'b1; end
	end
	else if (waits && (srise || age[2])) begin q_s2 <= q_wait; waits <= 1'b0; end
end
assign dout_a0 = q_v[0];
assign dout_a1 = q_v[1];
assign dout_b0 = q_v[2];
assign dout_b1 = q_v[3];
assign ch2dout = q_s2;

endmodule

`default_nettype wire
