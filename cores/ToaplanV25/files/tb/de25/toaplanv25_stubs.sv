// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/toaplanv25_top.sh: the core PLL's two outputs.
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk;
assign outclk_1 = ~refclk;
assign locked   = ~rst;
endmodule
