// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pll_video112.sv -- the video clock on the DE25-Nano (de25/README.md)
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

// CONTRACT. rtl/pll_video112.v's module as an IOPLL (de25_pll_vid_alt, de25/vid_alt_mhz) at an HVIO site. Such a PLL does not lock on CLK_50M, which
// starts at the fabric's release (docs/DE25_PLL.md 2.2): it takes PLL_REFCLK, and the gate lets its clock out from CLK_50M's second edge.

`default_nettype none

module pll_video112
(
	input  wire refclk,     // PLL_REFCLK: the board's 50 MHz from user mode on
	input  wire rst,        // PLL_REFRST
	input  wire clk_fab,    // CLK_50M: its first edges are the fabric's release
	output wire outclk_0,   // 112.000000 MHz: CLK_VIDEO, DDRAM_CLK
	output wire locked
);

wire      clk_pll;
reg [1:0] rel = 2'b00;
always @(posedge clk_fab) rel <= {rel[0], 1'b1};

de25_pll_vid_alt pll_vid(.refclk(refclk), .rst(rst), .outclk_0(clk_pll), .locked(locked));
de25_clkgate gate_vid(.inclk(clk_pll), .ena(rel[1]), .outclk(outclk_0));

endmodule

`default_nettype wire
