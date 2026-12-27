// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  mgc_rom_a5.sv -- rtl/mgc_rom/mgc_rom.v's module on the DE25-Nano: the Gold Card boot ROM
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

// Upstream's name and ports; the build lists this file in place of rtl/mgc_rom/mgc_rom.v. Read data two clocks after the
// address, as there (outdata_reg_a CLOCK0). de25/tools/ql_mif.py makes the .mif from upstream's .hex.
module mgc_rom
(
	input  wire [14:0] address,
	input  wire        clock,
	output reg  [15:0] q
);

wire [15:0] rom_q;
a5_spram_sz #(.addr_width(15), .data_width(16), .numwords(32768), .mem_init_file("de25/rtl/mgc_rom.mif"), .mem_name("GCROM")) rom
(
	.clock  (clock),
	.address(address),
	.data   (16'd0),
	.enable (1'b1),
	.wren   (1'b0),
	.q      (rom_q),
	.cs     (1'b1)
);

always @(posedge clock) q <= rom_q;

endmodule

`default_nettype wire
