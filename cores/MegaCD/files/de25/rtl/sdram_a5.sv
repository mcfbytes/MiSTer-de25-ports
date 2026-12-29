// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sdram_a5.sv -- the Mega CD core's SDRAM controller on the DE25-Nano
//  After rtl/sdram.sv, Copyright (c) 2018 Sorgelig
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

// rtl/sdram.sv's ports, priorities, busy and data timing at CAS latency 3: ACTIVE goes out in the clock that takes
// the request, one clock before the DE10's; PRECHARGE is explicit. Refresh gets tRFC, and init its refreshes (de25/NOTES.md, "SDRAM").
module sdram
#(
	parameter INIT_LOG = 15    // 2^INIT_LOG clocks from init's fall to the first request (305 us); less in a bench
)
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

	input  wire        init,       // high until the PLL has locked; any clock
	input  wire        clk,
	input  wire        clk_ph,     // clk at the SDRAM's phase, a PLL output

	input  wire        quiesce,    // any clock: take no request and issue no command once the slot has ended
	output reg         parked,     // quiet: clk and clk_ph may stop

	input  wire [24:1] addr0,
	input  wire        rd0,
	input  wire        wrl0,
	input  wire        wrh0,
	input  wire [15:0] din0,
	output wire [15:0] dout0,
	output wire        busy0,

	input  wire [24:1] addr1,
	input  wire        rd1,
	input  wire        wrl1,
	input  wire        wrh1,
	input  wire [15:0] din1,
	output wire [15:0] dout1,
	output wire        busy1,

	input  wire [24:1] addr2,
	input  wire        rd2,
	input  wire        wrl2,
	input  wire        wrh2,
	input  wire [15:0] din2,
	output wire [15:0] dout2,
	output wire        busy2
);

assign SDRAM_nCS = 1'b0;
assign SDRAM_CKE = 1'b1;
de25_sdram_clk sdram_clk(.clk(clk_ph), .SDRAM_CLK(SDRAM_CLK));

localparam CMD_NOP          = 3'b111;
localparam CMD_ACTIVE       = 3'b011;
localparam CMD_READ         = 3'b101;
localparam CMD_WRITE        = 3'b100;
localparam CMD_PRECHARGE    = 3'b010;
localparam CMD_AUTO_REFRESH = 3'b001;
localparam CMD_LOAD_MODE    = 3'b000;

// single writes, CAS latency 3, sequential, burst 1
localparam [12:0] MODE = {3'b000, 1'b1, 2'b00, 3'd3, 1'b0, 3'd0};

// a slot: ACTIVE in the clock that leaves IDLE, READ or WRITE two clocks later (tRCD), PRECHARGE five later (tRAS
// 42 ns; two before the next ACTIVE, tRP), the word six later
localparam [3:0] ST_IDLE = 4'd0, ST_COL = 4'd2, ST_PRE = 4'd5, ST_LAST = 4'd6, ST_RLAST = 4'd8;

// refresh, in clocks since the last one (tREFI 7.81 us is 838 clocks NTSC, 830 PAL)
localparam [9:0] RFS_EARLY = 10'd512, RFS_AFTER = 10'd640, RFS_DUE = 10'd766, RFS_FORCE = 10'd820;
localparam [4:0] RECENT = 5'd16;

// no initial value: a power-up 1 would put an inverter behind the pad register; SDRAM_CLK starts after clk
reg  [2:0] cmd;
always_comb {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = cmd;

reg  [3:0] state = ST_IDLE;
reg        rfs = 1'b0;       // the slot is a refresh
reg        we = 1'b0;
reg  [8:0] col = 9'd0;
reg  [1:0] dqm = 2'b00;
reg [15:0] data = 16'd0;
reg  [2:0] ram_req = 3'd0;
reg  [2:0] old_rd = 3'd0, old_wr = 3'd0;
reg        after = 1'b0;     // the first clock after an access slot
reg  [9:0] rfs_cnt = 10'd0;
reg  [4:0] age0 = 5'd31, age1 = 5'd31;   // clocks since port 0's and port 1's last request was taken

// the pins: write data loads every clock (no enable, so it packs beside dq_oe); read data is taken every clock
reg [15:0] dq_out = 16'd0;
reg        dq_oe = 1'b0;
reg [15:0] dq_in = 16'd0;
assign SDRAM_DQ = dq_oe ? dq_out : 16'hZZZZ;
always @(posedge clk) begin
	dq_out <= data;
	dq_in  <= SDRAM_DQ;
end

// the word is in dq_in for the clock after the capture and in hold from then on
reg [15:0] hold = 16'd0;
reg        fresh = 1'b0;
wire [15:0] dout = fresh ? dq_in : hold;
always @(posedge clk) if (fresh) hold <= dq_in;
assign dout0 = dout;
assign dout1 = dout;
assign dout2 = dout;

assign busy0 = ram_req[0];
assign busy1 = ram_req[1];
assign busy2 = ram_req[2];

wire [2:0] wr = {wrl2 | wrh2, wrl1 | wrh1, wrl0 | wrh0};
wire [2:0] rd = {rd2, rd1, rd0};
wire [2:0] ask = (~old_rd & rd) | (~old_wr & wr);
wire       any = |ask;
wire [2:0] win = ask[0] ? 3'b001 : ask[1] ? 3'b010 : 3'b100;

wire [24:1] w_addr = win[0] ? addr0 : win[1] ? addr1 : addr2;
wire [15:0] w_data = win[0] ? din0 : win[1] ? din1 : din2;
wire        w_we   = |(win & wr);
wire  [1:0] w_be   = win[0] ? {wrh0, wrl0} : win[1] ? {wrh1, wrl1} : {wrh2, wrl2};

// A due refresh waits for the clock after an access, when that port cannot ask again within it; a waiting request
// goes first until RFS_FORCE.
reg rfs_early = 1'b0, rfs_after = 1'b0, rfs_due = 1'b0, rfs_force = 1'b0;
wire rfs_ok = rfs_due | (after & (rfs_after | (rfs_early & age0 < RECENT & age1 < RECENT)));

reg [1:0] init_s = 2'b11, q_s = 2'b00;
reg [INIT_LOG-1:0] init_cnt = '1;
reg       ready = 1'b0;
initial parked = 1'b0;

always @(posedge clk) begin
	init_s <= {init_s[0], init};
	q_s    <= {q_s[0], quiesce};

	cmd   <= CMD_NOP;
	dq_oe <= 1'b0;
	fresh <= 1'b0;
	after <= 1'b0;
	{SDRAM_DQMH, SDRAM_DQML} <= 2'b00;
	parked <= q_s[1] & (state == ST_IDLE);

	old_rd <= old_rd & rd;
	old_wr <= old_wr & wr;

	if (~&rfs_cnt) rfs_cnt <= rfs_cnt + 10'd1;
	if (~&age0) age0 <= age0 + 5'd1;
	if (~&age1) age1 <= age1 + 5'd1;
	rfs_early <= rfs_cnt >= RFS_EARLY;
	rfs_after <= rfs_cnt >= RFS_AFTER;
	rfs_due   <= rfs_cnt >= RFS_DUE;
	rfs_force <= rfs_cnt >= RFS_FORCE;

	if (init_s[1]) begin
		init_cnt <= '1;
		ready    <= 1'b0;
		state    <= ST_IDLE;
		ram_req  <= 3'd0;
		SDRAM_A  <= 13'd0;
		SDRAM_BA <= 2'b00;
	end
	else if (!ready) begin
		// the wait, then PRECHARGE ALL, eight AUTO REFRESH 16 clocks apart, LOAD MODE
		if (!q_s[1] || init_cnt[INIT_LOG-1:8] != 0) init_cnt <= init_cnt - 1'd1;
		SDRAM_A  <= 13'd0;
		SDRAM_BA <= 2'b00;
		if (init_cnt[INIT_LOG-1:8] == 0 && !q_s[1]) begin
			if (init_cnt[7:0] == 8'd240) begin cmd <= CMD_PRECHARGE; SDRAM_A[10] <= 1'b1; end
			if (init_cnt[3:0] == 4'd0 && init_cnt[7:4] <= 4'd14 && init_cnt[7:4] >= 4'd7) cmd <= CMD_AUTO_REFRESH;
			if (init_cnt[7:0] == 8'd64) begin cmd <= CMD_LOAD_MODE; SDRAM_A <= MODE; end
			if (init_cnt[7:0] == 8'd0) begin ready <= 1'b1; rfs_cnt <= 10'd0; end
		end
	end
	else if (state == ST_IDLE) begin
		// the row and bank of the request that would win; harmless with NOP or AUTO REFRESH
		SDRAM_A  <= w_addr[13:1];
		SDRAM_BA <= w_addr[24:23];
		col      <= w_addr[22:14];
		data     <= w_data;
		we       <= w_we;
		dqm      <= w_we ? ~w_be : 2'b00;
		if (q_s[1]) begin end
		else if (any && !rfs_force) begin
			cmd     <= CMD_ACTIVE;
			ram_req <= win;
			old_rd  <= (old_rd & rd) | (win & rd);
			old_wr  <= (old_wr & wr) | (win & wr);
			rfs     <= 1'b0;
			state   <= 4'd1;
			if (win[0]) age0 <= 5'd0;
			if (win[1]) age1 <= 5'd0;
		end
		else if (rfs_ok || rfs_force) begin
			cmd     <= CMD_AUTO_REFRESH;
			rfs     <= 1'b1;
			rfs_cnt <= 10'd0;
			{rfs_early, rfs_after, rfs_due, rfs_force} <= 4'b0000;
			state   <= 4'd1;
		end
	end
	else begin
		state <= state + 4'd1;
		if (!rfs && state == ST_COL) begin
			// the column, A10 low from here to the PRECHARGE (this bank only); the masks are also on A12:11, as MiSTer's modules have them
			cmd     <= we ? CMD_WRITE : CMD_READ;
			SDRAM_A <= {dqm, 2'b00, col};
			{SDRAM_DQMH, SDRAM_DQML} <= dqm;
			dq_oe   <= we;
		end
		if (!rfs && state == ST_PRE) cmd <= CMD_PRECHARGE;
		if (!rfs && state == ST_LAST) begin
			fresh   <= 1'b1;
			ram_req <= 3'd0;
			after   <= 1'b1;
			state   <= ST_IDLE;
		end
		if (rfs && state == ST_RLAST) state <= ST_IDLE;
	end
end

endmodule

`default_nettype wire
