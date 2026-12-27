// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pm_spram.sv -- rtl/spram.vhd's entity for the DE25-Nano (de25/README.md, "Porting a core")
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

// The two generics' names pokemon_mini.sv uses, on the framework's M20K form (de25/rtl/ram_a5.sv, a5_spram_sz).
// A read in the clock of a write is undefined here; both users hold the address after a write (de25/NOTES.md).

module spram #(
	parameter init_file = " ",
	parameter widthad_a = 8,
	parameter width_a   = 8
) (
	input  wire                 clock,
	input  wire [widthad_a-1:0] address,
	input  wire [width_a-1:0]   data,
	input  wire                 wren,
	output wire [width_a-1:0]   q
);

a5_spram_sz #(.addr_width(widthad_a), .data_width(width_a), .numwords(2**widthad_a), .mem_init_file(init_file)) ram
(
	.clock(clock), .address(address), .data(data), .enable(1'b1), .wren(wren), .q(q), .cs(1'b1)
);

endmodule

`default_nettype wire
