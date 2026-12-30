// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/nmk16_top.sh: the core's PLLs (de25/core_mhz, vid_mhz, vid_alt_mhz)
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_2, outclk_1, outclk_0} = {~refclk, refclk, refclk};
assign locked   = ~rst;
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk;
assign locked   = ~rst;
endmodule
module de25_pll_vid_alt(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk;
assign locked   = ~rst;
endmodule
module de25_clkgate(input wire inclk, input wire ena, output wire outclk);
assign outclk = inclk & ena;
endmodule
