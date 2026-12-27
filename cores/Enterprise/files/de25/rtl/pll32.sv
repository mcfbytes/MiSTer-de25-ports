// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pll32.sv -- the Enterprise's 32 and 96 MHz clocks on the DE25-Nano (de25/README.md)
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

// Enterprise.sv's `pll32` under MISTER_DE25: de25_pll_core for de25/core_mhz, from BF23. outclk_0 is clock32, outclk_1 the
// SDRAM controller's 96 MHz in step with it, outclk_2 the same 96 MHz late, for SDRAM_CLK only.
// `por` holds the IOPLL in reset until 15 refclk edges after the release; it has no reset input by design.

module pll32
(
	input  wire refclk,
	input  wire rst,
	output wire outclk_0,
	output wire outclk_1,
	output wire outclk_2,
	output wire locked
);

reg [3:0] por = 4'hF;
always @(posedge refclk) if (por != 4'd0) por <= por - 4'd1;

de25_pll_core pll_core(.refclk(refclk), .rst(rst | (por != 4'd0)), .outclk_0(outclk_0), .outclk_1(outclk_1), .outclk_2(outclk_2),
	.locked(locked));

endmodule

`default_nettype wire
