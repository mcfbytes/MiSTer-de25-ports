// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  cart_sdram.sv -- the cartridge ROM's SDRAM controller on the DE25-Nano (de25/NOTES.md, "SDRAM")
//
//  After rtl/sdram.sv, Copyright (c) 2018 Sorgelig: its address map, mode register and refresh by repeated reads.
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

// CONTRACT. clk and clk_sys come from one PLL, so the crossings are timed, not synchronised. rd_stb: at most one in 8
// clk_sys. rd_data holds that byte 6 clk_sys later. wr_stb: only while wr_busy was 0 in the clock before.

module cart_sdram #(
	parameter [13:0] INIT_WAIT = 14'd10239   // 256 us of clock before the first command
) (
	inout  wire [15:0] SDRAM_DQ,
	output reg  [12:0] SDRAM_A,
	output wire        SDRAM_DQML,
	output wire        SDRAM_DQMH,
	output reg   [1:0] SDRAM_BA,
	output wire        SDRAM_nCS,
	output reg         SDRAM_nWE,
	output reg         SDRAM_nRAS,
	output reg         SDRAM_nCAS,
	output wire        SDRAM_CLK,
	output wire        SDRAM_CKE,

	input  wire        init,       // asynchronous: 1 until the PLL has locked
	input  wire        clk,        // 40 MHz
	input  wire        clk_ph,     // clk at the SDRAM_CLK phase (de25/core_mhz)

	input  wire        clk_sys,    // 32 MHz: everything below
	input  wire        rd_stb,
	input  wire [24:0] rd_addr,
	output reg   [7:0] rd_data,
	input  wire        wr_stb,
	input  wire [24:0] wr_addr,
	input  wire  [7:0] wr_data,
	output wire        wr_busy
);

assign SDRAM_nCS = 1'b0;
assign SDRAM_CKE = 1'b1;
assign {SDRAM_DQMH, SDRAM_DQML} = SDRAM_A[12:11];

de25_sdram_clk sdramclk(.clk(clk_ph), .SDRAM_CLK(SDRAM_CLK));

// single writes, CAS latency 2, sequential, burst of 1
localparam [12:0] MODE = {3'b000, 1'b1, 2'b00, 3'd2, 1'b0, 3'd0};

localparam [2:0]
	STATE_IDLE  = 3'd0,
	STATE_START = 3'd1,            // ACTIVE, REFRESH or a start-up command
	STATE_CONT  = 3'd2,            // READ or WRITE: tRCD is 1 clock, 25 ns
	STATE_READY = 3'd5,            // the word taken from the pins one clock ago; last state
	STATE_LAST  = STATE_READY;

localparam [2:0]
	MODE_NORMAL = 3'd0,
	MODE_NOP    = 3'd1,
	MODE_PRE    = 3'd2,
	MODE_REF    = 3'd3,
	MODE_LDM    = 3'd4;

localparam [2:0]
	CMD_NOP          = 3'b111,
	CMD_ACTIVE       = 3'b011,
	CMD_READ         = 3'b101,
	CMD_WRITE        = 3'b100,
	CMD_PRECHARGE    = 3'b010,
	CMD_AUTO_REFRESH = 3'b001,
	CMD_LOAD_MODE    = 3'b000;

// ---- clk_sys: a request is a toggle, its address and data held beside it ----
reg         rq = 1'b0, wq = 1'b0;
reg  [24:0] ra = 25'd0, wa = 25'd0;
reg   [7:0] wd = 8'd0;
reg         wk = 1'b0;             // clk: the last write request taken
reg         wk_s = 1'b0;
reg   [7:0] dout = 8'd0;           // clk

always @(posedge clk_sys) begin
	if (rd_stb) begin
		ra <= rd_addr;
		rq <= ~rq;
	end
	if (wr_stb) begin
		wa <= wr_addr;
		wd <= wr_data;
		wq <= ~wq;
	end
	wk_s    <= wk;
	rd_data <= dout;
end

assign wr_busy = wr_stb | (wq != wk_s);

// ---- clk: the requests, one register after the crossing ----
reg         rq_r = 1'b0, wq_r = 1'b0;
reg  [24:0] ra_r = 25'd0, wa_r = 25'd0;
reg   [7:0] wd_r = 8'd0;
always @(posedge clk) begin
	rq_r <= rq;
	ra_r <= ra;
	wq_r <= wq;
	wa_r <= wa;
	wd_r <= wd;
end

reg   [2:0] state = STATE_IDLE;
reg   [2:0] mode = MODE_NOP;
reg  [22:0] a = 23'd0;
reg   [1:0] bank = 2'd0;
reg  [15:0] data = 16'd0;
reg         we = 1'b0;             // the access is a write
reg         rd = 1'b0;             // the access answers a read request, from the chip or from `word`
reg         ram_req = 1'b0;        // the access goes to the chip; without it the slot is a REFRESH
reg         rk = 1'b0;             // the last read request taken
reg  [23:0] last_a = 24'd0;        // the word address in `word`
reg         last_v = 1'b0;
reg   [8:0] ref_cnt = 9'd0;        // clocks since the last REFRESH, saturating
wire        ref_due = ref_cnt[8];  // 6.4 us; the chip asks for one each 7.8 us

// access manager. A word read twice running is not read again: its slot is a REFRESH, as in rtl/sdram.sv
always @(posedge clk) begin
	if (state == STATE_IDLE && mode == MODE_NORMAL) begin
		we      <= 1'b0;
		rd      <= 1'b0;
		ram_req <= 1'b0;
		if (wq_r != wk && !ref_due) begin
			wk        <= wq_r;
			{bank, a} <= wa_r;
			data      <= {wd_r, wd_r};
			we        <= 1'b1;
			ram_req   <= 1'b1;
			last_v    <= 1'b0;
			state     <= STATE_START;
		end
		else if (rq_r != rk) begin
			rk        <= rq_r;
			{bank, a} <= ra_r;
			rd        <= 1'b1;
			ram_req   <= !last_v || last_a != ra_r[24:1];
			last_a    <= ra_r[24:1];
			last_v    <= 1'b1;
			state     <= STATE_START;
		end
		else if (ref_due) state <= STATE_START;
	end
	else state <= (state == STATE_LAST) ? STATE_IDLE : state + 3'd1;

	if (mode != MODE_NORMAL || (state == STATE_START && !ram_req)) ref_cnt <= 9'd0;
	else if (!ref_due) ref_cnt <= ref_cnt + 9'd1;

	if (mode != MODE_NORMAL) last_v <= 1'b0;
end

// start-up: INIT_WAIT clocks, PRECHARGE ALL, 9 AUTO REFRESH, LOAD MODE, one empty round
reg   [1:0] init_s = 2'b11;
reg  [13:0] init_wait = INIT_WAIT;
reg   [3:0] step = 4'd12;
always @(posedge clk) begin
	init_s <= {init_s[0], init};
	if (init_s[1]) begin
		init_wait <= INIT_WAIT;
		step      <= 4'd12;
		mode      <= MODE_NOP;
	end
	else if (init_wait != 14'd0) init_wait <= init_wait - 14'd1;
	else if (state == STATE_LAST) begin
		if (step != 4'd0) step <= step - 4'd1;
		mode <= (step == 4'd12) ? MODE_PRE :
		        (step >= 4'd3)  ? MODE_REF :
		        (step == 4'd2)  ? MODE_LDM :
		        (step == 4'd1)  ? MODE_NOP : MODE_NORMAL;
	end
end

// the pins: every register loads on every clock, so the fitter can place it in the I/O cell
reg  [15:0] dq_o = 16'd0, dq_i = 16'd0;
reg         dq_oe = 1'b0;
reg  [15:0] word = 16'd0;
assign SDRAM_DQ = dq_oe ? dq_o : 16'hZZZZ;

wire  [1:0] dqm = {we & ~a[0], we & a[0]};

always @(posedge clk) begin
	{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_NOP;
	SDRAM_A  <= 13'd0;
	SDRAM_BA <= (mode == MODE_NORMAL) ? bank : 2'b00;
	dq_o     <= data;
	dq_oe    <= 1'b0;
	dq_i     <= SDRAM_DQ;

	if (state == STATE_START) begin
		case (mode)
			MODE_NORMAL: begin
				{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= ram_req ? CMD_ACTIVE : CMD_AUTO_REFRESH;
				SDRAM_A <= a[13:1];
			end
			MODE_PRE: begin
				{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_PRECHARGE;
				SDRAM_A <= 13'b0010000000000;
			end
			MODE_REF: {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AUTO_REFRESH;
			MODE_LDM: begin
				{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_LOAD_MODE;
				SDRAM_A <= MODE;
			end
			default: ;
		endcase
	end

	if (state == STATE_CONT && mode == MODE_NORMAL && ram_req) begin
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= we ? CMD_WRITE : CMD_READ;
		SDRAM_A <= {dqm, 2'b10, a[22:14]};     // A10: auto precharge
		dq_oe   <= we;
	end

	// READ left at STATE_CONT; the pins were sampled two clocks after it, one clock earlier than rtl/sdram.sv does
	if (state == STATE_READY && rd) begin
		if (ram_req) word <= dq_i;
		dout <= ram_req ? (a[0] ? dq_i[15:8] : dq_i[7:0]) : (a[0] ? word[15:8] : word[7:0]);
	end
end

endmodule

`default_nettype wire
