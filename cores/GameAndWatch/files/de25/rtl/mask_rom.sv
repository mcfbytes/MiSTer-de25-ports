// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  mask_rom.sv -- the LCD mask store on the DE25-Nano, no megafunction of the Cyclone V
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

// rtl/ip/mask_rom.v (49,920 x 40, one port, registered output) for Agilex 5: q two clocks after the address, zero at
// power-up. The output register is here, after the multiplexer that joins the M20K blocks.

module mask_rom
(
	input  wire [15:0] address,
	input  wire        clock,
	input  wire [39:0] data,
	input  wire        wren,
	output reg  [39:0] q
);

wire [39:0] ram_q;
initial q = 40'd0;
always @(posedge clock) q <= ram_q;

a5_spram_sz #(.addr_width(16), .data_width(40), .numwords(49920), .mem_name("MASK")) ram
(
	.clock(clock), .address(address), .data(data), .enable(1'b1), .wren(wren), .q(ram_q), .cs(1'b1)
);

endmodule

`default_nettype wire
