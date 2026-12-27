// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pll_cpu.sv -- the Atom's 32 MHz CPU clock on the DE25-Nano (de25/README.md)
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

// rtl/pll_cpu.v's module and ports on the DE25: de25_pll_core (de25/core_mhz) on CLK_50M, in the form of the Template's
// pll.sv. `por` holds it in reset until 15 clocks after the fabric's release, so it locks to a running reference.

module pll_cpu
(
	input  wire refclk,
	input  wire rst,
	output wire outclk_0,
	output wire locked
);

reg [3:0] por = 4'hF;
always @(posedge refclk) if (por != 4'd0) por <= por - 4'd1;

de25_pll_core pll_core(.refclk(refclk), .rst(rst | (por != 4'd0)), .outclk_0(outclk_0), .locked(locked));

endmodule

`default_nettype wire
