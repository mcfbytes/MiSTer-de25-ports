// SPDX-License-Identifier: GPL-3.0-or-later
// The core PLL's stand-in for the elaboration (four outputs; the framework's stand-in has one).
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire outclk_3, output wire locked);
assign outclk_0 = refclk, outclk_1 = refclk, outclk_2 = refclk, outclk_3 = refclk, locked = 1'b1;
endmodule
