// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  mcd_ram_a5.sv -- the Mega CD core's RAM cores on the DE25-Nano (Agilex 5)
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

// tb/de25/megacd_ram.sh defines MCD_A5_RDW_X: an array read of the word written in that clock then reads X.
`ifdef MCD_A5_RDW_X
`define A5_RAW(hit, w, v) ((hit) ? {w{1'bx}} : (v))
`else
`define A5_RAW(hit, w, v) (v)
`endif

// The inferred M20K cores behind mcd_ram_a5.vhd, after the SNES port's F1 to F4 (de25/NOTES.md, "Block RAM").
// Every array is no_rw_check: the read-during-write answers are built in logic around it.

// One port: read data one clock after the address; a write reads its own new data.
module mcd_a5_sp #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire [AW-1:0] addr,
	input  wire [DW-1:0] d,
	input  wire          we,
	output wire [DW-1:0] q
);

(* ramstyle = "no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] q_raw = 0, d_q = 0;
reg          new_q = 0;
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;

always @(posedge clk) begin
	if (we) mem[addr] <= d;
	q_raw <= `A5_RAW(we, DW, mem[addr]);
	new_q <= we;
	d_q   <= d;
end

assign q = new_q ? d_q : q_raw;

endmodule


// Two ports of one width on one clock. Each reads its own new data and the word as it was before the other port's
// write of that clock: writes land a clock late and are forwarded. Of two writes to one word, port B's lands.
module mcd_a5_tdp #(
	parameter AW  = 8,
	parameter DW  = 8
) (
	input  wire          clk,
	input  wire [AW-1:0] addr_a,
	input  wire [DW-1:0] d_a,
	input  wire          we_a,
	output wire [DW-1:0] q_a,
	input  wire [AW-1:0] addr_b,
	input  wire [DW-1:0] d_b,
	input  wire          we_b,
	output wire [DW-1:0] q_b
);

(* ramstyle = "no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] qa_raw = 0, qb_raw = 0, fa = 0, fb = 0;
reg          sa = 0, sb = 0;
reg [AW-1:0] pa_addr = 0, pb_addr = 0;
reg [DW-1:0] pa_d = 0, pb_d = 0;
reg          pa_we = 0, pb_we = 0;
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;

assign q_a = sa ? fa : qa_raw;
assign q_b = sb ? fb : qb_raw;

wire pa_lands = pa_we && !(pb_we && pb_addr == pa_addr);

always @(posedge clk) begin
	pa_we <= we_a; pa_addr <= addr_a; pa_d <= d_a;
	pb_we <= we_b; pb_addr <= addr_b; pb_d <= d_b;
end

always @(posedge clk) begin
	if (pa_lands) mem[pa_addr] <= pa_d;
	qa_raw <= `A5_RAW((pa_lands && pa_addr == addr_a) || (pb_we && pb_addr == addr_a), DW, mem[addr_a]);
	sa <= 1'b1;
	if (we_a)                                fa <= d_a;
	else if (pb_we && pb_addr == addr_a)     fa <= pb_d;
	else if (pa_we && pa_addr == addr_a)     fa <= pa_d;
	else                                     sa <= 1'b0;
end

always @(posedge clk) begin
	if (pb_we) mem[pb_addr] <= pb_d;
	qb_raw <= `A5_RAW((pa_lands && pa_addr == addr_b) || (pb_we && pb_addr == addr_b), DW, mem[addr_b]);
	sb <= 1'b1;
	if (we_b)                                fb <= d_b;
	else if (pb_we && pb_addr == addr_b)     fb <= pb_d;
	else if (pa_we && pa_addr == addr_b)     fb <= pa_d;
	else                                     sb <= 1'b0;
end

endmodule


// A narrow port A and a wide port B on one clock, as WDW/NDW lanes; lane 0 is the wide word's low bits.
// Narrow address n is wide word n / R, lane n mod R; A's read goes through a lane select taken with its address.
module mcd_a5_lanes #(
	parameter NAW = 9,
	parameter NDW = 8,
	parameter WAW = 8,
	parameter WDW = 16
) (
	input  wire           clk,
	input  wire [NAW-1:0] addr_a,
	input  wire [NDW-1:0] d_a,
	input  wire           we_a,
	output wire [NDW-1:0] q_a,
	input  wire [WAW-1:0] addr_b,
	input  wire [WDW-1:0] d_b,
	input  wire           we_b,
	output wire [WDW-1:0] q_b
);

localparam R  = WDW / NDW;
localparam LB = NAW - WAW;

wire [LB-1:0]  lane = addr_a[LB-1:0];
reg  [LB-1:0]  lane_q = 0;
wire [WDW-1:0] qa_lanes;

always @(posedge clk) lane_q <= lane;

genvar k;
generate
for (k = 0; k < R; k = k + 1) begin : g_lane
	mcd_a5_tdp #(.AW(WAW), .DW(NDW)) ram (
		.clk(clk),
		.addr_a(addr_a[NAW-1:LB]), .d_a(d_a), .we_a(we_a && lane == k), .q_a(qa_lanes[k*NDW +: NDW]),
		.addr_b(addr_b), .d_b(d_b[k*NDW +: NDW]), .we_b(we_b), .q_b(q_b[k*NDW +: NDW])
	);
end
endgenerate

assign q_a = qa_lanes[lane_q*NDW +: NDW];

endmodule

`undef A5_RAW
`default_nettype wire
