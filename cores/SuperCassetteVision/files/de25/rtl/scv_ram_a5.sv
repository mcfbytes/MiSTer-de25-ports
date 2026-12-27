// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  scv_ram_a5.sv -- the Super Cassette Vision core's block RAMs on the DE25-Nano (Agilex 5)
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

// CONTRACT. One port, one clock, registered read, for the core's RAMs whose DE10 text Quartus Prime Pro may build as
// registers. Which RAM uses which form, and why each gives the core the DE10's data: de25/NOTES.md, "Block RAM".
// SCV_A5_RDW_BAD (the benches): a lane read in the clock that writes it returns wrong data, the M20K's don't-care.
`ifdef SCV_A5_RDW_BAD
`define A5_RAW(we, v) ((we) ? ~(v) : (v))
`else
`define A5_RAW(we, v) (v)
`endif

// One lane. The array is in a module of its own because Quartus Prime Pro makes registers of an array that a generate
// loop declares. A written word's q is don't-care; ZERO = 1 writes the power-up zeros down, for a simulator.
module scv_a5_lane #(
	parameter AW   = 7,
	parameter LW   = 8,
	parameter ZERO = 0
) (
	input  wire          clk,
	input  wire [AW-1:0] a,
	input  wire          we,
	input  wire [LW-1:0] d,
	output reg  [LW-1:0] q
);

(* ramstyle = "M20K, no_rw_check" *) reg [LW-1:0] mem [0:2**AW-1];

generate
if (ZERO != 0) begin : g_zero
	integer i;
	initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;
end
endgenerate

always @(posedge clk) begin
	if (we) mem[a] <= d;
	q <= `A5_RAW(we, mem[a]);
end

endmodule


// LANES equal write lanes, each a memory of its own (no byte enables to infer).
module scv_a5_spram #(
	parameter AW    = 7,
	parameter DW    = 32,
	parameter LANES = 4,
	parameter ZERO  = 0
) (
	input  wire             clk,
	input  wire [AW-1:0]    a,
	input  wire [LANES-1:0] we,
	input  wire [DW-1:0]    d,
	output wire [DW-1:0]    q
);

localparam LW = DW / LANES;

genvar k;
generate
for (k = 0; k < LANES; k = k + 1) begin : g_lane
	scv_a5_lane #(.AW(AW), .LW(LW), .ZERO(ZERO)) lane
		(.clk(clk), .a(a), .we(we[k]), .d(d[k*LW +: LW]), .q(q[k*LW +: LW]));
end
endgenerate

endmodule


// Video RAM: rtl/scv/epochtv1/dpram.sv's port 1 as rtl/scv/scv.sv wires it (nCE = ~en, nWE = ~we, nOE = we).
// q changes only on a clock that reads, as d does there, and holds through writes and unselected clocks.
module scv_a5_vram #(
	parameter AW = 11,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire          en,
	input  wire          we,
	input  wire [AW-1:0] a,
	input  wire [DW-1:0] d,
	output wire [DW-1:0] q
);

wire [DW-1:0] raw;
reg  [DW-1:0] hold;
reg           rd_q = 0;

always @(posedge clk) begin
	rd_q <= en & ~we;
	if (rd_q) hold <= raw;
end

scv_a5_spram #(.AW(AW), .DW(DW), .LANES(1)) ram (.clk(clk), .a(a), .we(en & we), .d(d), .q(raw));

assign q = rd_q ? raw : hold;

endmodule


// CPU internal RAM: the DE10 writes on the falling edge, so the read on the next rising edge sees the new byte.
// Here the write is on that rising edge and the new byte is forwarded: q is the DE10's on every clock.
module scv_a5_wram #(
	parameter AW = 7,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire [AW-1:0] a,
	input  wire          we,
	input  wire [DW-1:0] d,
	output wire [DW-1:0] q
);

wire [DW-1:0] raw;
reg  [DW-1:0] fwd_d;
reg           fwd = 0;

always @(posedge clk) begin
	fwd   <= we;
	fwd_d <= d;
end

scv_a5_spram #(.AW(AW), .DW(DW), .LANES(1), .ZERO(1)) ram (.clk(clk), .a(a), .we(we), .d(d), .q(raw));

assign q = fwd ? fwd_d : raw;

endmodule

`undef A5_RAW
`default_nettype wire
