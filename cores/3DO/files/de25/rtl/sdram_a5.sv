// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sdram_a5.sv -- the 3DO's DRAM on the DE25-Nano's SDRAM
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

// rtl/sdram.sv's part under MISTER_DE25: the same client ports and the same data at the same clocks, 100 MHz, CL2, bursts
// of one. Upstream's commands break this SDRAM's tRRD and tRAS and its start-up refreshes nothing (de25/NOTES.md, "SDRAM").
//
// A bus cycle is 8 clocks; slot is the clock's place in it, 1 being the second clock of MADAM's PHASE1. The left half
// is bank 0, the right half bank 1 of chip 0 (IS42VM16320G: 4 banks, 8192 rows, 1024 columns).
//   slot 0 PRE L, RD L    1 PRE R, RD R    2 WR L, late PRE L    3 WR R    4 REF, late PRE R    5 ACT L    6 WR L    7 ACT R, WR R
// Upstream opens the right half at slot 6, 10 ns after the left (tRRD is 12). The late precharges close a row that was
// opened and not used: at slots 0 and 1 it would have been open for 30 ns (tRAS is 42).

module sdram (
	inout  wire [15:0] SDRAM_DQ,
	output reg  [12:0] SDRAM_A,
	output wire        SDRAM_DQML,
	output wire        SDRAM_DQMH,
	output reg   [1:0] SDRAM_BA,
	output reg         SDRAM_nCS,
	output reg         SDRAM_nWE,
	output reg         SDRAM_nRAS,
	output reg         SDRAM_nCAS,
	output wire        SDRAM_CLK,
	output wire        SDRAM_CKE,

	input  wire        init,           // a fall starts the initialisation again, as upstream
	input  wire        clk,
	input  wire        clk_sdr,        // clk at the SDRAM's phase (de25/rtl/pll.sv)
	input  wire        locked,         // the PLL's, any domain
	input  wire        sync,           // MADAM's PHASE1

	input  wire [22:2] laddr,
	input  wire  [1:0] lwe,
	input  wire        lras,
	input  wire  [3:0] lcode,
	input  wire [22:2] raddr,
	input  wire  [1:0] rwe,
	input  wire        rras,
	input  wire  [3:0] rcode,

	input  wire [31:0] din,
	output reg  [31:0] dout,

	input  wire        rfs             // not used, as upstream
);

localparam [2:0] NOP = 3'b111, ACT = 3'b011, RD = 3'b101, WR = 3'b100, PRE = 3'b010, REF = 3'b001, LMR = 3'b000;
localparam [3:0] C_START = 4'h8, C_READ = 4'h1, C_WRITE = 4'h2, C_REF = 4'h4, C_SREF = 4'hC;
// single writes, CAS latency 2, bursts of one
localparam [12:0] MODE = 13'b000_1_00_010_0_000;

// ---- initialisation: 328 us of clock after the lock, then precharge, eight refreshes and the mode (1.8 us) ----
reg  [1:0] lk = 2'b00;
reg [15:0] ini = 16'd0;                // [15] the wait is over, [9:4] the step, [3:0] 16 clocks a step
reg        ready = 1'b0;
reg        init_q = 1'b0;
reg  [2:0] i_cmd = NOP;
always @(posedge clk) begin
	lk     <= {lk[0], locked};
	init_q <= init;
	i_cmd  <= NOP;
	if (!lk[1]) begin ready <= 1'b0; ini <= 16'd0; end
	else if (init_q && !init && ready) begin ready <= 1'b0; ini <= 16'h8000; end
	else if (!ready) begin
		ini <= ini + 16'd1;
		if (ini[15] && ini[3:0] == 4'd8) case (ini[9:4])
			6'd0:    i_cmd <= PRE;
			6'd1, 6'd2, 6'd3, 6'd4, 6'd5, 6'd6, 6'd7, 6'd8: i_cmd <= REF;
			6'd9:    i_cmd <= LMR;
			default: ;
		endcase
		if (ini[15] && ini[9:0] == {6'd10, 4'd15}) ready <= 1'b1;
	end
end

// ---- the place in the bus cycle ----
reg  [3:0] st = 4'd8;                  // 1 to 8, and 8 until the next PHASE1
reg        sync_q = 1'b0;
always @(posedge clk) begin
	sync_q <= sync;
	if (!ready)               st <= 4'd8;
	else if (sync && !sync_q) st <= 4'd1;
	else if (st < 4'd8)       st <= st + 4'd1;
end
wire [2:0] slot = st[2:0];

// ---- the command of this clock ----
reg  [2:0] c_cmd = NOP;
reg        c_bank = 1'b0;
reg [22:1] c_addr = 22'd0;
reg [15:0] c_data = 16'd0;
reg  [1:0] c_be = 2'b00;
reg        l_open = 1'b0, r_open = 1'b0;
reg        l_late = 1'b0, r_late = 1'b0;  // to be precharged as soon as tRAS allows
reg  [2:0] l_age = 3'd7, r_age = 3'd7;    // clocks since the row opened
wire       l_ok = l_age >= 3'd4, r_ok = r_age >= 3'd4;
wire       all_shut = !l_open && !r_open && !l_late && !r_late;
always @(posedge clk) begin
	c_cmd <= NOP;
	if (!l_ok) l_age <= l_age + 3'd1;
	if (!r_ok) r_age <= r_age + 3'd1;
	if (!ready) begin
		{l_open, r_open, l_late, r_late} <= 4'd0;
		c_cmd  <= i_cmd;
		c_bank <= 1'b0;
	end
	else begin
		if (lras && lcode == C_START && slot == 3'd5) begin
			c_cmd <= ACT; c_bank <= 1'b0; c_addr <= {laddr, 1'b0};
			l_open <= 1'b1; l_age <= 3'd0;
		end
		if (rras && rcode == C_START && slot == 3'd7) begin
			c_cmd <= ACT; c_bank <= 1'b1; c_addr <= {raddr, 1'b0};
			r_open <= 1'b1; r_age <= 3'd0;
		end
		if (lras && lcode == C_READ && slot == 3'd0 && l_open) begin
			c_cmd <= RD; c_bank <= 1'b0; c_addr <= {laddr, 1'b0};
		end
		if (rras && rcode == C_READ && slot == 3'd1 && r_open) begin
			c_cmd <= RD; c_bank <= 1'b1; c_addr <= {raddr, 1'b0};
		end
		if (lras && lcode == C_WRITE && (slot == 3'd2 || slot == 3'd6) && l_open) begin
			c_cmd <= WR; c_bank <= 1'b0; c_addr <= {laddr, 1'b0}; c_be <= lwe; c_data <= din[31:16];
		end
		if (rras && rcode == C_WRITE && (slot == 3'd3 || slot == 3'd7) && r_open) begin
			c_cmd <= WR; c_bank <= 1'b1; c_addr <= {raddr, 1'b0}; c_be <= rwe; c_data <= din[15:0];
		end
		// MADAM's refresh, and one in the video RAM's write cycles
		if (slot == 3'd4 && all_shut && (lras ? (lcode == C_REF || lcode == C_SREF) : (!rras && lcode == C_WRITE)))
			c_cmd <= REF;
		if (!lras && l_open && slot == 3'd0) begin
			l_open <= 1'b0;
			if (l_ok) begin c_cmd <= PRE; c_bank <= 1'b0; end
			else l_late <= 1'b1;
		end
		if (!rras && r_open && slot == 3'd1) begin
			r_open <= 1'b0;
			if (r_ok) begin c_cmd <= PRE; c_bank <= 1'b1; end
			else r_late <= 1'b1;
		end
		if (l_late && l_ok && (st == 4'd8 || slot == 3'd2)) begin c_cmd <= PRE; c_bank <= 1'b0; l_late <= 1'b0; end
		if (r_late && r_ok && slot == 3'd4)                 begin c_cmd <= PRE; c_bank <= 1'b1; r_late <= 1'b0; end
	end
end

// ---- the pins: every output from its own register ----
reg [15:0] dq_o  = 16'd0;
reg        dq_oe = 1'b0;
initial {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE, SDRAM_nCS, SDRAM_BA, SDRAM_A} = {NOP, 1'b1, 2'd0, 13'd0};
always @(posedge clk) begin
	{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= c_cmd;
	SDRAM_nCS <= (c_cmd == NOP);
	if (c_cmd != NOP) SDRAM_BA <= {1'b0, c_bank};
	case (c_cmd)
		ACT:     SDRAM_A <= {1'b0, c_addr[22:11]};
		RD:      SDRAM_A <= {3'b000, c_addr[10:1]};
		WR:      SDRAM_A <= {~c_be, 1'b0, c_addr[10:1]};
		PRE:     SDRAM_A <= ready ? 13'd0 : 13'h0400;   // A10: all banks
		LMR:     SDRAM_A <= MODE;
		default: ;
	endcase
	dq_o  <= c_data;
	dq_oe <= (c_cmd == WR);
end
assign SDRAM_DQ  = dq_oe ? dq_o : 16'hZZZZ;
assign {SDRAM_DQMH, SDRAM_DQML} = SDRAM_A[12:11];
assign SDRAM_CKE = 1'b1;
de25_sdram_clk sdram_clk(.clk(clk_sdr), .SDRAM_CLK(SDRAM_CLK));

// ---- the data, at upstream's clocks: a word is sampled 3 clocks after its command is on the pins ----
reg [31:0] rbuf = 32'd0;
reg  [4:0] rd_q = 5'd0;
initial dout = 32'd0;
always @(posedge clk) begin
	rbuf <= {rbuf[15:0], SDRAM_DQ};
	rd_q <= {rd_q[3:0], c_cmd == RD};
	if (rd_q[4]) dout <= rbuf;
end

endmodule

`default_nettype wire
