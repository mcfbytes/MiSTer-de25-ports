// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  tgfx_ram_a5.sv -- the TurboGrafx-16 core's RAM cores on the DE25-Nano (Agilex 5)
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

// tb/de25/tgfx_ram.sh defines TGFX_A5_RDW_X: an array read of the word written in that clock then reads X.
`ifdef TGFX_A5_RDW_X
`define A5_RAW(hit, w, v) ((hit) ? {w{1'bx}} : (v))
`else
`define A5_RAW(hit, w, v) (v)
`endif

// The inferred cores behind de25/rtl/tgfx_ram_a5.vhd (which shape uses which: de25/NOTES.md, "Block RAM").
// Every array is no_rw_check: the DE10's read-during-write answers are built in logic around it.

// Two ports of one width on one clock, both reading and writing; a port reads its own new data. A read of the word
// the other port writes in that clock is the M20K's don't-care answer, the DE10's setting too.
module tgfx_a5_tdp #(
	parameter AW = 8,
	parameter DW = 8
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
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;

always @(posedge clk) begin
	if (we_a) mem[addr_a] <= d_a;
	qa_raw <= `A5_RAW(we_a || (we_b && addr_b == addr_a), DW, mem[addr_a]);
	sa <= we_a;
	fa <= d_a;
end

always @(posedge clk) begin
	if (we_b) mem[addr_b] <= d_b;
	qb_raw <= `A5_RAW(we_b || (we_a && addr_a == addr_b), DW, mem[addr_b]);
	sb <= we_b;
	fb <= d_b;
end

assign q_a = sa ? fa : qa_raw;
assign q_b = sb ? fb : qb_raw;

endmodule


// A narrow port A and a wide port B on one clock, as WDW/NDW lanes of tgfx_a5_tdp; lane 0 is the wide word's low bits.
module tgfx_a5_lanes #(
	parameter NAW = 11,
	parameter NDW = 8,
	parameter WAW = 10,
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
	tgfx_a5_tdp #(.AW(WAW), .DW(NDW)) ram (
		.clk(clk),
		.addr_a(addr_a[NAW-1:LB]), .d_a(d_a), .we_a(we_a && lane == k), .q_a(qa_lanes[k*NDW +: NDW]),
		.addr_b(addr_b), .d_b(d_b[k*NDW +: NDW]), .we_b(we_b), .q_b(q_b[k*NDW +: NDW])
	);
end
endgenerate

assign q_a = qa_lanes[lane_q*NDW +: NDW];

endmodule


// One port narrower than any M20K shape, packed WDW/NDW words to a RAM word: a write reads its word, then puts it
// back one clock later, forwarded meanwhile, so the port behaves as a plain RAM with new data on a write.
module tgfx_a5_pack #(
	parameter NAW = 17,
	parameter NDW = 4,
	parameter WAW = 16,
	parameter WDW = 8
) (
	input  wire           clk,
	input  wire [NAW-1:0] addr,
	input  wire [NDW-1:0] d,
	input  wire           we,
	output wire [NDW-1:0] q
);

localparam LB = NAW - WAW;

(* ramstyle = "no_rw_check" *) reg [WDW-1:0] mem [0:2**WAW-1];
reg  [WDW-1:0] raw = 0, fwd_d = 0;
reg            fwd = 0, we_q = 0;
reg  [WAW-1:0] wa_q = 0;
reg  [LB-1:0]  lane_q = 0;
reg  [NDW-1:0] d_q = 0;
integer i;

initial for (i = 0; i < 2**WAW; i = i + 1) mem[i] = 0;

wire [WAW-1:0] wa  = addr[NAW-1:LB];
wire [WDW-1:0] cur = fwd ? fwd_d : raw;
reg  [WDW-1:0] mrg;
always @* begin
	mrg = cur;
	mrg[lane_q*NDW +: NDW] = d_q;
end

always @(posedge clk) begin
	if (we_q) mem[wa_q] <= mrg;
	raw    <= `A5_RAW(we_q && wa_q == wa, WDW, mem[wa]);
	fwd    <= we_q && wa_q == wa;
	fwd_d  <= mrg;
	we_q   <= we;
	wa_q   <= wa;
	lane_q <= addr[LB-1:0];
	d_q    <= d;
end

assign q = we_q ? d_q : cur[lane_q*NDW +: NDW];

endmodule


// MB128: a 1-bit port A over a 16-bit port B (the M20K has no 1-bit shape). A's write takes a second clock to put
// its word back, so A's writes must be two clocks apart and q_a follows a write one clock late (de25/NOTES.md).
module tgfx_a5_bit #(
	parameter WAW = 16
) (
	input  wire           clk,
	input  wire [WAW+3:0] addr_a,
	input  wire           d_a,
	input  wire           we_a,
	output wire           q_a,
	input  wire [WAW-1:0] addr_b,
	input  wire [15:0]    d_b,
	input  wire           we_b,
	output wire [15:0]    q_b
);

reg            put = 0, bit_q = 0;
reg  [WAW+3:0] addr_q = 0;
wire [WAW+3:0] addr = put ? addr_q : addr_a;
wire [15:0]    word;
reg  [15:0]    mrg;

always @* begin
	mrg = word;
	mrg[addr_q[3:0]] = bit_q;
end

always @(posedge clk) begin
	put    <= we_a && !put;
	bit_q  <= d_a;
	addr_q <= addr;
end

tgfx_a5_tdp #(.AW(WAW), .DW(16)) ram (
	.clk(clk),
	.addr_a(addr[WAW+3:4]), .d_a(mrg), .we_a(put), .q_a(word),
	.addr_b(addr_b), .d_b(d_b), .we_b(we_b), .q_b(q_b)
);

assign q_a = word[addr_q[3:0]];

endmodule

`undef A5_RAW
`default_nettype wire
