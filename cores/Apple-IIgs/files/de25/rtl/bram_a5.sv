// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  bram_a5.sv -- the core's two-port RAM as Agilex 5 builds it (de25/NOTES.md, "Block RAM")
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

// In place of rtl/dpram_bram.vhd (an altsyncram). Name, generics and ports are upstream's, but Verilog has no port
// defaults: every instance connects every input. Every instance has one clock on both ports: slowram's port B is moved to it in rtl/iigs.sv.
module bram #(
	parameter width_a   = 8,
	parameter widthad_a = 10
) (
	input  wire                 clock_a,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	input  wire                 enable_a,
	input  wire                 wren_a,
	output wire [width_a-1:0]   q_a,

	input  wire                 clock_b,     // not used: clock_a's net at every instance
	input  wire [widthad_a-1:0] address_b,
	input  wire [width_a-1:0]   data_b,
	input  wire                 enable_b,
	input  wire                 wren_b,
	output wire [width_a-1:0]   q_b
);

wire [width_a-1:0] ram_a, ram_b;
a5_tdp #(.ABITS(widthad_a), .BYTES(1), .BSIZE(width_a)) ram (
	.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a & enable_a), .byteena_a(1'b1), .q_a(ram_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b & enable_b), .byteena_b(1'b1), .q_b(ram_b)
);

// A RAM with an enable inside is not inferred: the output shows the RAM's word after an enabled edge and holds it over
// the others. An enable tied to 1 leaves nothing of this (the registers start at the value they keep).
reg               en_a_d = 1'b1, en_b_d = 1'b1;
reg [width_a-1:0] hold_a = '0,   hold_b = '0;
always @(posedge clock_a) begin
	en_a_d <= enable_a;
	en_b_d <= enable_b;
	if (en_a_d) hold_a <= ram_a;
	if (en_b_d) hold_b <= ram_b;
end
assign q_a = en_a_d ? ram_a : hold_a;
assign q_b = en_b_d ? ram_b : hold_b;

endmodule

`default_nettype wire
