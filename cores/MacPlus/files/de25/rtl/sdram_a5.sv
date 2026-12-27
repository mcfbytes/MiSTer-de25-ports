//
// sdram.v
//
// sdram controller implementation for the MiST board
// 
// Copyright (c) 2015 Till Harbaum <till@harbaum.org> 
// 
// This source file is free software: you can redistribute it and/or modify 
// it under the terms of the GNU General Public License as published 
// by the Free Software Foundation, either version 3 of the License, or 
// (at your option) any later version. 
// 
// This source file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of 
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the 
// GNU General Public License for more details.
// 
// You should have received a copy of the GNU General Public License 
// along with this program.  If not, see <http://www.gnu.org/licenses/>. 
//

// rtl/sdram.v for the DE25-Nano's 1.8 V chips. Every command of an access leaves on the same clock as there; new are the
// start-up, the registers at the data pins and the clock pin (de25/NOTES.md, "SDRAM").
module sdram 
(
	// interface to the first of the board's two chips
	output              sd_clk,
	inout      [15:0]   sd_data,    // 16 bit bidirectional data bus
	output reg [12:0]   sd_addr,    // 13 bit multiplexed address bus
	output     [1:0]    sd_dqm,     // two byte masks
	output reg [1:0]    sd_ba,      // two banks
	output              sd_cs,      // a single chip select
	output              sd_we,      // write enable
	output              sd_ras,     // row address select
	output              sd_cas,     // columns address select

	// cpu/chipset interface
	input               init,       // high until the PLL has locked
	input               clk_64,     // sdram is accessed at 62.6688MHz
	input               clk_sd,     // the same clock at the pins' phase (de25/core_up)
	input               clk_8,      // 8MHz chipset clock to which sdram state machine is synchonized
	output              ready,      // the start-up is over: accesses count from here

	input [15:0]        din,        // data input from chipset/cpu
	output reg [15:0]   dout,       // data output to chipset/cpu
	input [23:0]        addr,       // 24 bit word address
	input [1:0]         ds,         // upper/lower data strobe
	input               oe,         // cpu/chipset requests read
	input               we          // cpu/chipset requests write
);

localparam RASCAS_DELAY   = 3'd2;   // tRCD=18ns -> 2 cycles@62.67MHz
localparam BURST_LENGTH   = 3'b000; // 000=1, 001=2, 010=4, 011=8
localparam ACCESS_TYPE    = 1'b0;   // 0=sequential, 1=interleaved
localparam CAS_LATENCY    = 3'd2;   // 2/3 allowed
localparam OP_MODE        = 2'b00;  // only 00 (standard operation) allowed
localparam NO_WRITE_BURST = 1'b1;   // 0= write burst enabled, 1=only single access write

localparam [12:0] MODE = { 3'b000, NO_WRITE_BURST, OP_MODE, CAS_LATENCY, ACCESS_TYPE, BURST_LENGTH}; 


// ---------------------------------------------------------------------
// ------------------------ cycle state machine ------------------------
// ---------------------------------------------------------------------

// It wraps from T7 to T0 on the rising edge of clk_8

localparam [2:0] STATE_FIRST     = 3'd0;   // first state in cycle
localparam [2:0] STATE_CMD_START = 3'd0;   // state in which a new command can be started
localparam [2:0] STATE_CMD_CONT  = STATE_CMD_START + RASCAS_DELAY; // command can be continued
localparam [2:0] STATE_READ      = STATE_CMD_CONT + CAS_LATENCY + 3'd1; // the pins' register takes the word
localparam [2:0] STATE_LAST      = 3'd7;   // last state in cycle

reg [2:0] t = 3'd0;
always @(posedge clk_64) begin
	// force counter to pass state 0 exactly after the rising edge of clk_8
	if(((t == STATE_LAST)  && ( clk_8 == 0)) ||
		((t == STATE_FIRST) && ( clk_8 == 1)) ||
		((t != STATE_LAST) && (t != STATE_FIRST)))
			t <= t + 3'd1;
end

// ---------------------------------------------------------------------
// --------------------------- startup/reset ---------------------------
// ---------------------------------------------------------------------

// Counted in cycles of 8 clocks (127.7ns): 1790 of them (228us) idle, then PRECHARGE ALL, 8 AUTO REFRESH, LOAD MODE,
// one command a cycle. The chip asks for 200us.
reg [11:0] reset = 12'd1800;
reg  [1:0] init_s = 2'b11;
always @(posedge clk_64) begin
	init_s <= {init_s[0], init};
	if(init_s[1]) reset <= 12'd1800;
	else if((t == STATE_LAST) && (reset != 0))
		reset <= reset - 12'd1;
end

assign ready = (reset == 0);

// ---------------------------------------------------------------------
// ------------------ generate ram control signals ---------------------
// ---------------------------------------------------------------------

// all possible commands
localparam [2:0] CMD_NOP             = 3'b111;
localparam [2:0] CMD_ACTIVE          = 3'b011;
localparam [2:0] CMD_READ            = 3'b101;
localparam [2:0] CMD_WRITE           = 3'b100;
localparam [2:0] CMD_PRECHARGE       = 3'b010;
localparam [2:0] CMD_AUTO_REFRESH    = 3'b001;
localparam [2:0] CMD_LOAD_MODE       = 3'b000;

reg [2:0] sd_cmd = CMD_NOP;   // current command sent to sd ram

// drive control signals according to current command. The select stays low: high would select the board's second chip
assign sd_cs  = 1'b0;
assign sd_ras = sd_cmd[2];
assign sd_cas = sd_cmd[1];
assign sd_we  = sd_cmd[0];
assign sd_dqm = sd_addr[12:11];

// the data pins' registers load on every clock, with no enable, so that they fit the I/O cells
reg [15:0] dq_o, dq_q;
reg        dq_oe = 1'b0;
assign sd_data = dq_oe ? dq_o : 16'hZZZZ;
always @(posedge clk_64) begin
	dq_q <= sd_data;
	dq_o <= din;
end

reg oe_latch = 1'b0, we_latch = 1'b0;

always @(posedge clk_64) begin
	sd_cmd <= CMD_NOP;  // default: idle
	dq_oe  <= 1'b0;

	if(reset != 0) begin
		// initialization takes place at the end of the reset phase
		if(t == STATE_CMD_START) begin

			if(reset == 10) begin
				sd_cmd <= CMD_PRECHARGE;
				sd_addr <= 13'b0010000000000;      // precharge all banks
			end

			if(reset >= 2 && reset <= 9) sd_cmd <= CMD_AUTO_REFRESH;

			if(reset == 1) begin
				sd_cmd <= CMD_LOAD_MODE;
				sd_addr <= MODE;
				sd_ba <= 2'b00;
			end

		end
		{oe_latch, we_latch} <= 2'b00;
	end else begin
		// normal operation

		// RAS phase
		// -------------------  cpu/chipset read/write ----------------------
		if(t == STATE_CMD_START) begin
			{oe_latch, we_latch} <= {oe, we};
			if (we || oe) begin
				sd_cmd <= CMD_ACTIVE;
				sd_addr <= { 1'b0, addr[19:8] };
				sd_ba <= addr[21:20];
			end
		// ------------------------ no access --------------------------
			else begin
				sd_cmd <= CMD_AUTO_REFRESH;
			end
		end

		// CAS phase 
		if(t == STATE_CMD_CONT && (we_latch || oe_latch)) begin
			sd_cmd <= we_latch?CMD_WRITE:CMD_READ;
			dq_oe  <= we_latch;     // dq_o takes din on this same clock
			// always return both bytes in a read. The cpu may not
			// need it, but the caches need to be able to store everything
			sd_addr <= { we_latch ? ~ds : 2'b00, 2'b10, addr[22], addr[7:0] };  // auto precharge
		end

		// Data ready: one clock after rtl/sdram.v, one clock before it is used (clk_sys, last quarter of clk_8)
		if (t == STATE_READ + 3'd1 && oe_latch) dout <= dq_q;

	end
end

de25_sdram_clk sdramclk
(
	.clk(clk_sd),
	.SDRAM_CLK(sd_clk)
);

endmodule
