// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pll_c128.sv -- the VDC's clocks and the choice of CLK_VIDEO on the DE25-Nano (de25/NOTES.md, "Clocks")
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

// c128.sv's `pll_vdc` under MISTER_DE25: 32 MHz exactly, and its double for the picture, from one VCO. The PLL sits at an
// HVIO site, so it takes PLL_REFCLK. It stays in reset, its outputs low, until CLK_50M runs: no edge before the release.
module pll_vdc
(
	input  wire refclk,    // PLL_REFCLK
	input  wire rst,       // PLL_REFRST
	input  wire clk_50m,   // CLK_50M: no edge before the release
	output wire outclk_0,  // 32 MHz
	output wire outclk_1,  // 64 MHz
	output wire locked     // asynchronous, as the DE10's
);

reg [3:0] por = 4'hF;
always @(posedge clk_50m) if (por != 4'd0) por <= por - 4'd1;
reg por_r = 1'b1;
always @(posedge clk_50m) por_r <= (por != 4'd0);

de25_pll_vid_alt pll_vdc_i(.refclk(refclk), .rst(rst | por_r), .outclk_0(outclk_1), .outclk_1(outclk_0), .locked(locked));

endmodule


// video_switch.sv's `pll_video` under MISTER_DE25: a glitch-free selector of two running clocks in place of the retuning.
// locked falls for 128 CLK_50M cycles at a change, as the DE10's PLL loses its lock, and with src_locked.
module pll_video
(
	input  wire refclk,      // CLK_50M
	input  wire clk_vic2x,   // twice clk_sys, of the region that runs
	input  wire clk_vdc2x,   // twice clk_vdc
	input  wire src_locked,  // both core PLLs' lock, low across a region switch (any clock)
	input  wire vic,         // 1: the picture is the VIC's or side by side (the output's domain)
	output wire outclk_0,
	output wire locked       // refclk's domain
);

// starts on the VIC's clock, which has no edge before the release; sel moves only to a source that is locked
reg       sel = 1'b0;        // 1: the VDC's clock
reg [2:0] s_vic = 3'b111;
reg [1:0] s_src = 2'b00;
reg [6:0] cnt = 7'd0;
always @(posedge refclk) begin
	s_vic <= {s_vic[1:0], vic};
	s_src <= {s_src[0], src_locked};
	cnt   <= cnt + {6'd0, ~&cnt};
	if (!s_src[1]) cnt <= 7'd0;
	else if (s_vic[2] == s_vic[1] && sel != ~s_vic[2]) begin
		sel <= ~s_vic[2];
		cnt <= 7'd0;
	end
end
reg lock_r = 1'b0, vsel = 1'b0;
always @(posedge refclk) {lock_r, vsel} <= {&cnt, sel};
assign locked = lock_r;

mm_clkmux mux_vid(.inclk0x(clk_vic2x), .inclk1x(clk_vdc2x), .clkselect(vsel), .outclk(outclk_0));

endmodule

`default_nettype wire
