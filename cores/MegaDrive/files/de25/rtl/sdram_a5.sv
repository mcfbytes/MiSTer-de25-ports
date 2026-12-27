// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sdram_a5.sv -- the Mega Drive core's SDRAM controller on the DE25-Nano (rtl/sdram.sv on the DE10)
//  after rtl/sdram.sv, Copyright (c) 2018 Sorgelig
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

// CONTRACT. rtl/sdram.sv's module and handshake, at CAS latency 3 and inside the board chip's datasheet at 107.4 MHz:
// a request is taken, and its data acknowledged, on the clocks the DE10's controller uses (de25/NOTES.md, "SDRAM").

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

	input  wire        init,       // any domain
	input  wire        clk,
	input  wire        clk_ph,     // the chip's clock: clk at its phase (de25/core_up, de25/vid_mhz)
	input  wire        quiesce,    // any domain: take no request (de25/rtl/pll.sv switches the clocks)
	output reg         parked = 1'b0, // every bank idle and no command until quiesce falls

	input  wire [24:1] addr0,
	input  wire        wrl0,
	input  wire        wrh0,
	input  wire [15:0] din0,
	output wire [15:0] dout0,
	input  wire        req0,
	output reg         ack0 = 1'b0,

	input  wire [24:1] addr1,
	input  wire        wrl1,
	input  wire        wrh1,
	input  wire [15:0] din1,
	output wire [15:0] dout1,
	input  wire        req1,
	output reg         ack1 = 1'b0,

	input  wire [24:1] addr2,
	input  wire        wrl2,
	input  wire        wrh2,
	input  wire [15:0] din2,
	output wire [15:0] dout2,
	input  wire        req2,
	output reg         ack2 = 1'b0
);

assign SDRAM_nCS = 1'b0;
assign SDRAM_CKE = 1'b1;
de25_sdram_clk sdclk(.clk(clk_ph), .SDRAM_CLK(SDRAM_CLK));

localparam [2:0] CMD_NOP       = 3'b111;
localparam [2:0] CMD_ACTIVE    = 3'b011;
localparam [2:0] CMD_READ      = 3'b101;
localparam [2:0] CMD_WRITE     = 3'b100;
localparam [2:0] CMD_PRECHARGE = 3'b010;
localparam [2:0] CMD_REFRESH   = 3'b001;
localparam [2:0] CMD_LOAD_MODE = 3'b000;

localparam [12:0] MODE = 13'b000_1_00_011_0_000;   // single location writes, CL3, burst length 1

// An access: ACTIVE at 0 (the clock that takes the request), READ or WRITE at 2, PRECHARGE at 5, data at 6, free at 7.
// A refresh: 9 clocks. In ns at 107.386 MHz: tRCD 18.6, tRAS 46.6, tRP 18.6, tRC 65.2, tRFC 83.8.
localparam [3:0] ST_RW   = 4'd2;
localparam [3:0] ST_PRE  = 4'd5;
localparam [3:0] ST_DONE = 4'd6;
localparam [3:0] ST_REF  = 4'd8;

// Refresh: after a port 1 access from REF_SOON on, when port 1 is known to stay quiet; else at REF_LATE, behind a
// waiting port 1 request only. 8192 rows in 64 ms need 831 clocks at PAL's 106.4 MHz.
parameter REF_SOON  = 640;
parameter REF_LATE  = 812;
parameter INIT_WAIT = 21500;   // 200 us of running clock before the first command

reg   [3:0] st = 4'd0;
reg         act = 1'b0;        // an access, not a refresh, is in its slot
reg         we = 1'b0;
reg   [2:0] rq = 3'd0;         // whose access
reg   [1:0] dqm = 2'b00;
reg   [8:0] col = 9'd0;
reg   [1:0] ba = 2'b00;
reg  [15:0] data = 16'd0;
reg   [9:0] rc = 10'd0;        // clocks since the last refresh
reg         soon = 1'b0, late = 1'b0, ref_now = 1'b0;
reg   [3:0] owed = 4'd0;       // refreshes to make up after a park

reg         ready = 1'b0;      // the init sequence has ended
reg         run = 1'b0;        // requests are taken
reg  [15:0] icnt = 16'd0;
reg   [1:0] init_s = 2'b11, qu_s = 2'b00;

wire p0 = ack0 ^ req0;
wire p1 = ack1 ^ req1;
wire p2 = ack2 ^ req2;
wire [24:1] ma = p0 ? addr0 : p1 ? addr1 : addr2;
wire [15:0] md = p0 ? din0  : p1 ? din1  : din2;
wire  [1:0] mw = p0 ? {wrh0,wrl0} : p1 ? {wrh1,wrl1} : {wrh2,wrl2};

wire idle    = ready & (st == 4'd0);
wire take_rf = idle & ~parked & (ref_now | (late & ~(p1 & run)) | ((|owed) & ~qu_s[1]));
wire take_rq = idle & ~take_rf & run & (p0 | p1 | p2);

// SDRAM_DQ: data and enable are registers loaded every clock, and the pads are sampled every clock (I/O registers)
reg  [15:0] dq_o = 16'd0, dq_i = 16'd0, hold = 16'd0;
reg         dq_oe = 1'b0, fresh = 1'b0;
assign SDRAM_DQ = dq_oe ? dq_o : 16'hZZZZ;
wire [15:0] dout = fresh ? dq_i : hold;
assign dout0 = dout;
assign dout1 = dout;
assign dout2 = dout;

always @(posedge clk) begin
	init_s <= {init_s[0], init};
	qu_s   <= {qu_s[0], quiesce};

	rc   <= rc + {9'd0, ~&rc};
	soon <= (rc >= REF_SOON);
	late <= (rc >= REF_LATE);
	run    <= ready & ~qu_s[1] & ~parked & ~|owed;
	parked <= idle & qu_s[1] & ~run & ~ref_now & ~late;

	if(take_rf) begin
		st  <= 4'd1;
		act <= 1'b0;
		rc  <= 10'd0;
		{soon, late, ref_now} <= 3'b000;
		if(|owed) owed <= owed - 1'd1;
	end
	else if(take_rq) begin
		st  <= 4'd1;
		act <= 1'b1;
		we  <= |mw;
		dqm <= (|mw) ? ~mw : 2'b00;
		rq  <= {~p0 & ~p1, ~p0 & p1, p0};
	end
	else if(st != 4'd0) begin
		st <= st + 1'd1;
		if(act && st == ST_DONE) begin
			st <= 4'd0;
			if(rq[0]) ack0 <= req0;
			if(rq[1]) ack1 <= req1;
			if(rq[2]) ack2 <= req2;
			ref_now <= soon & rq[1];
		end
		if(!act && st == ST_REF) st <= 4'd0;
	end

	// a park lasts a few microseconds: the refreshes it held back follow it, and none falls inside it
	if(parked) begin
		{rc, soon, late} <= 12'd0;
		owed <= 4'd8;
		parked <= qu_s[1];
	end

	if(init_s[1]) begin
		ready <= 1'b0;
		run   <= 1'b0;
		icnt  <= 16'd0;
		st    <= 4'd0;
		act   <= 1'b0;
		owed  <= 4'd0;
	end
	else if(!ready) begin
		icnt <= icnt + 1'd1;
		if(icnt == INIT_WAIT + 175) ready <= 1'b1;
		rc <= 10'd0;
	end

	dq_i  <= SDRAM_DQ;
	fresh <= act & ~we & (st == ST_DONE);
	if(fresh) hold <= dq_i;
end

// PRECHARGE ALL, eight AUTO REFRESH 16 clocks apart, LOAD MODE
wire [15:0] ip = icnt - INIT_WAIT[15:0];
wire        ion = ~ready & (icnt >= INIT_WAIT[15:0]) & (ip[3:0] == 4'd0);

always @(posedge clk) begin
	// the pad registers: no clock enable on any of them
	{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <=
		(ion && ip[7:4] == 4'd0)                    ? CMD_PRECHARGE :
		(ion && ip[7:4] <= 4'd8)                    ? CMD_REFRESH :
		(ion && ip[7:4] == 4'd9)                    ? CMD_LOAD_MODE :
		take_rf                                     ? CMD_REFRESH :
		take_rq                                     ? CMD_ACTIVE :
		(act && st == ST_RW)                        ? (we ? CMD_WRITE : CMD_READ) :
		(act && st == ST_PRE)                       ? CMD_PRECHARGE :
		                                              CMD_NOP;
	if(!ready)             SDRAM_A <= (ip[7:4] == 4'd9) ? MODE : 13'h0400;
	else if(st == 4'd0)    SDRAM_A <= ma[13:1];
	else if(st == ST_RW)   SDRAM_A <= {4'b0000, col};
	else                   SDRAM_A <= 13'd0;

	SDRAM_BA <= !ready ? 2'b00 : (st == 4'd0) ? ma[24:23] : ba;

	{SDRAM_DQMH, SDRAM_DQML} <= (act && st == ST_RW) ? dqm : 2'b00;

	if(st == 4'd0) begin
		ba   <= ma[24:23];
		col  <= ma[22:14];
		data <= md;
	end
	dq_o  <= data;
	dq_oe <= act & we & (st == ST_RW);
end

endmodule

`default_nettype wire
