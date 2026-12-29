// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-in for the core's IOPLL (de25/core_mhz) in tb/de25/lynx_top.sh, where only names and widths count.
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign locked   = ~rst;
endmodule
