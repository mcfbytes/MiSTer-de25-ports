// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  gen_dpram_a5.sv -- rtl/gen_dpram.vhd on the DE25-Nano (Agilex 5)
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

// CONTRACT. A true dual-port RAM on ONE clock (clock_a; the caller ties clock_b to the same net), read data one clock after
// the address, a port's own new data on a write. A port whose enable is low writes nothing and keeps its last word.
// Every input must be tied: a module has none of the VHDL entity's port defaults. Why the enables stay outside: de25/NOTES.md.
module gen_dpram #(
	parameter addr_width_g = 8,
	parameter data_width_g = 8
) (
	input  wire [addr_width_g-1:0] address_a,
	input  wire [addr_width_g-1:0] address_b,
	input  wire                    clock_a,
	input  wire                    clock_b,
	input  wire [data_width_g-1:0] data_a,
	input  wire [data_width_g-1:0] data_b,
	input  wire                    enable_a,
	input  wire                    enable_b,
	input  wire                    wren_a,
	input  wire                    wren_b,
	output wire [data_width_g-1:0] q_a,
	output wire [data_width_g-1:0] q_b
);

wire [data_width_g-1:0] ram_a, ram_b;           // the array reads on every clock
reg  [data_width_g-1:0] hold_a = '0, hold_b = '0;
reg                     was_a = 1'b0, was_b = 1'b0;

a5_tdp #(.ABITS(addr_width_g), .BYTES(1), .BSIZE(data_width_g)) ram (
	.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a & enable_a), .byteena_a(1'b1), .q_a(ram_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b & enable_b), .byteena_b(1'b1), .q_b(ram_b)
);

always @(posedge clock_a) begin
	was_a <= enable_a;
	was_b <= enable_b;
	if (was_a) hold_a <= ram_a;
	if (was_b) hold_b <= ram_b;
end

assign q_a = was_a ? ram_a : hold_a;
assign q_b = was_b ? ram_b : hold_b;

endmodule

`default_nettype wire
