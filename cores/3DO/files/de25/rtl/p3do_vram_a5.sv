// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  p3do_vram_a5.sv -- the video RAM's block RAMs on the DE25-Nano (Agilex 5)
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

// rtl/3DO_mem.sv's three modules, and VRAM_FW and VRAM_COLOR of rtl/ddram.sv, under MISTER_DE25. Agilex 5 has neither a
// true dual-port RAM on two clocks nor one of two widths (de25/NOTES.md, "Block RAM").

// The serial port's row: 32 x 256 bits in eight write lanes, read without a clock.
module VRAM_SHIFTREG #(parameter addr_width = 9) (
	input  wire                  CLK,
	input  wire [addr_width-4:1] WADDR,
	input  wire          [255:0] DATA,
	input  wire            [7:0] WREN,
	input  wire [addr_width-4:1] RADDR,
	output wire          [255:0] Q
);

genvar k;
generate for (k = 0; k < 8; k = k + 1) begin : g_lane
	p3do_dpram #(.width(32), .widthad(addr_width-4)) ram (.inclock(CLK), .wraddress(WADDR), .data(DATA[k*32 +: 32]),
		.wren(WREN[k]), .byteena(1'b1), .rdaddress(RADDR), .q(Q[k*32 +: 32]),
		.outclock(1'b0), .aclr(1'b0), .inclocken(1'b1), .outclocken(1'b1), .rdaddressstall(1'b0),
		.wraddressstall(1'b0), .rden(1'b1));
end endgenerate

endmodule


// A window of the video RAM: 16 bits with byte writes on CLK, 256 bits on SCLK, which is 2 x CLK in phase. Both ports
// run on SCLK. CLK's port reads at the edge between two CLK edges and writes at the second one, so Q changes on CLK as
// the DE10's does, with the bytes written there merged in.
module VRAM_MEM #(
	parameter addr_width = 16,
	parameter PACKED     = (addr_width <= 14)   // 16-bit banks that are read, merged and written: half the M20K when 1K deep
) (
	input  wire                  CLK,
	input  wire [addr_width-1:0] ADDR,
	input  wire           [15:0] DATA,
	input  wire            [1:0] WREN,
	output wire           [15:0] Q,

	input  wire                  SCLK,
	input  wire [addr_width-1:4] SADDR,
	input  wire          [255:0] SDATA,
	input  wire                  SWREN,
	output wire          [255:0] SQ
);

localparam AW = addr_width - 4;

// second: this SCLK cycle ends with an edge of CLK
reg  t = 1'b0, t_s = 1'b0;
always @(posedge CLK)  t   <= ~t;
always @(posedge SCLK) t_s <= t;
wire second = ~(t ^ t_s);

// a 256-bit write to the same row at the edge that reads it: take its word
reg         byp   = 1'b0;
reg  [15:0] byp_d = 16'd0;
always @(posedge SCLK) begin
	byp   <= SWREN && (SADDR == ADDR[addr_width-1:4]);
	byp_d <= SDATA[{ADDR[3:0], 4'd0} +: 16];
end

wire [255:0] qa;
wire  [15:0] old = byp ? byp_d : qa[{ADDR[3:0], 4'd0} +: 16];
wire  [15:0] mrg = {WREN[1] ? DATA[15:8] : old[15:8], WREN[0] ? DATA[7:0] : old[7:0]};
reg   [15:0] q_r = 16'd0;
always @(posedge CLK) q_r <= mrg;
assign Q = q_r;

genvar b, l;
generate for (b = 0; b < 16; b = b + 1) begin : g_bank
	wire sel = second && (ADDR[3:0] == b);
	if (PACKED) begin : g_w16
		p3do_tdp #(.AW(AW), .DW(16)) ram (.clk(SCLK),
			.addr_a(ADDR[addr_width-1:4]), .data_a(mrg), .we_a(sel & |WREN), .q_a(qa[b*16 +: 16]),
			.addr_b(SADDR), .data_b(SDATA[b*16 +: 16]), .we_b(SWREN), .q_b(SQ[b*16 +: 16]));
	end
	else for (l = 0; l < 2; l = l + 1) begin : g_w8
		p3do_tdp #(.AW(AW), .DW(8)) ram (.clk(SCLK),
			.addr_a(ADDR[addr_width-1:4]), .data_a(DATA[l*8 +: 8]), .we_a(sel & WREN[l]), .q_a(qa[b*16+l*8 +: 8]),
			.addr_b(SADDR), .data_b(SDATA[b*16+l*8 +: 8]), .we_b(SWREN), .q_b(SQ[b*16+l*8 +: 8]));
	end
end endgenerate

endmodule


// VE's line buffer: it writes on CLK0 only and reads on CLK1 only.
module VE_LINE_BUF (
	input  wire        CLK0,
	input  wire [10:0] ADDR0,
	input  wire [23:0] DATA0,
	input  wire        WREN0,
	output wire [23:0] Q0,

	input  wire        CLK1,
	input  wire [10:0] ADDR1,
	input  wire [23:0] DATA1,
	input  wire        WREN1,
	output wire [23:0] Q1
);

p3do_sdp #(.AW(11), .DW(24)) ram (.wclk(CLK0), .we(WREN0), .waddr(ADDR0), .wdata(DATA0), .rclk(CLK1), .raddr(ADDR1), .q(Q1));
assign Q0 = 24'd0;

endmodule


// The flash-write bits of the video RAM in DDR: 128K x 1 (port 1 looks up and clears) and 8K x 16 (port 2 sets), as one
// 16-bit true dual-port RAM. A clear reads its word, takes the bit out and writes it back.
//   the word is on the RAM's output already (the usual case) : written at the DE10's edge
//   BLIND1 (the first bit of a word of a row transfer)       : the word is written as 0; its other 15 bits follow
//   neither                                                  : read first, and HOLD: one clock later Q1 is not a look-up
module VRAM_FW #(parameter addr_width = 18) (
	input  wire                  CLK,
	input  wire [addr_width-1:1] ADDR1,
	input  wire                  WREN1,
	input  wire                  BLIND1,
	output wire                  Q1,
	output reg                   HOLD,

	input  wire [addr_width-1:5] ADDR2,
	input  wire           [15:0] DATA2,
	input  wire                  WREN2
);

localparam AW = addr_width - 5;

wire [AW-1:0] w1 = ADDR1[addr_width-1:5];
reg  [AW-1:0] la = 0;                  // the word on the RAM's output, and the bit looked up
reg     [3:0] lb = 4'd0;
reg           pend = 1'b0;             // a clear whose word has just been read
reg     [3:0] pb = 4'd0;
reg           byp = 1'b0;
reg    [15:0] byp_d = 16'd0;
wire   [15:0] ram_q;
wire   [15:0] qw   = byp ? byp_d : ram_q;
wire          hit  = (la == w1);
wire [AW-1:0] aw   = pend ? la : w1;
wire          we   = pend | (WREN1 & (hit | BLIND1));
wire   [15:0] wd   = pend ? qw & ~(16'd1 << pb) : hit ? qw & ~(16'd1 << ADDR1[4:1]) : 16'd0;
wire          same = WREN2 && (ADDR2 == aw);

initial HOLD = 1'b0;
always @(posedge CLK) begin
	la    <= aw;
	lb    <= ADDR1[4:1];
	pb    <= ADDR1[4:1];
	pend  <= WREN1 & ~hit & ~BLIND1 & ~pend;
	HOLD  <= pend;
	byp   <= same;
	byp_d <= DATA2;
end
assign Q1 = qw[lb];

// port 2 wins a word both write
p3do_tdp #(.AW(AW), .DW(16)) ram (.clk(CLK),
	.addr_a(aw), .data_a(wd), .we_a(we & ~same), .q_a(ram_q),
	.addr_b(ADDR2), .data_b(DATA2), .we_b(WREN2), .q_b());

endmodule


// The flash-write colour of each row: both of the DE10's ports are on one clock already.
module VRAM_COLOR #(parameter addr_width = 18) (
	input  wire                  CLK,
	input  wire [addr_width-1:9] WADDR,
	input  wire           [31:0] DATA,
	input  wire                  WREN,
	input  wire [addr_width-1:9] RADDR,
	output wire           [31:0] Q
);

p3do_sdp #(.AW(addr_width-9), .DW(32)) ram (.wclk(CLK), .we(WREN), .waddr(WADDR), .wdata(DATA), .rclk(CLK), .raddr(RADDR), .q(Q));

endmodule

`default_nettype wire
