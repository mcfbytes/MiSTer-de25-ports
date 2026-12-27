// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  video_clk.sv -- the Archimedes core's video clock on the DE25-Nano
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

// CONTRACT. In place of the DE10's VIDEO_PLL, VIDEO_PLL_CFG and VIDEO_PLL_PROFILE: `outclk` is the clock of the wanted
// profile (0: 48, 1: 50.350877, 2: 72, 3: 96 MHz) and `busy` is high while it changes, 8192 clocks as the DE10's SETTLE.
// Three fixed IOPLLs on PLL_REFCLK and a glitch-free selector: none of these clocks is ever retuned or trimmed.
// SEAM: a framework PLL with several rates can replace the inside; `locked` and `busy` are all that Archie.sv sees.

module video_clk
(
	input  wire       refclk,   // PLL_REFCLK: BF23, from user mode
	input  wire       rst,      // PLL_REFRST
	input  wire       clk_fab,  // CLK_50M: its first edges are the fabric's release
	input  wire       clk,      // clk_sys
	input  wire       reset,
	input  wire [1:0] desired,
	output wire       outclk,
	output wire       locked,
	output wire       busy
);

wire c96, c48, c50, c72, lk_vid, lk_alt, lk_alt2;
de25_pll_vid      pll_vid     (.refclk(refclk), .rst(rst), .outclk_0(c96), .outclk_1(c48), .locked(lk_vid));
de25_pll_vid_alt  pll_vid_alt (.refclk(refclk), .rst(rst), .outclk_0(c50), .locked(lk_alt));
de25_pll_vid_alt2 pll_vid_alt2(.refclk(refclk), .rst(rst), .outclk_0(c72), .locked(lk_alt2));

// The PLLs run before the release and nothing behind them may: the selector's enable opens on CLK_50M's second edge.
reg [1:0] rel = 2'b00;
always @(posedge clk_fab) rel <= {rel[0], 1'b1};

// locked is asynchronous: two flops
reg [1:0] lock_s = 2'b00;
always @(posedge clk) lock_s <= {lock_s[0], lk_vid & lk_alt & lk_alt2};
assign locked = lock_s[1];

// The video side is in reset while `busy`, so a moment at another profile's rate (two select bits move) does no harm.
reg  [1:0] sel = 2'd3;
reg [12:0] cnt = 13'd0;
reg        bsy = 1'b1;
assign busy = bsy;
always @(posedge clk) begin
	if (reset) begin
		sel <= 2'd3;
		cnt <= 13'd0;
		bsy <= 1'b1;
	end
	else if (bsy) begin
		cnt <= cnt + 1'd1;
		if (&cnt) bsy <= 1'b0;
	end
	else if (desired != sel) begin
		sel <= desired;
		cnt <= 13'd0;
		bsy <= 1'b1;
	end
end

de25_clkmux4 sel_vid(.inclk0x(c48), .inclk1x(c50), .inclk2x(c72), .inclk3x(c96), .clkselect(sel), .ena(rel[1]), .outclk(outclk));

endmodule

`default_nettype wire
