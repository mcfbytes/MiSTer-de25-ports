// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/irem_top.sh: the core's PLL with the three outputs de25/core_mhz gives it (the framework's stand-in has one)
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1,
                     output wire outclk_2, output wire locked);
assign outclk_0 = refclk;
assign outclk_1 = refclk;
assign outclk_2 = ~refclk;
assign locked   = ~rst;
endmodule
// the two other sets and their selector (de25/vid_mhz, vid_alt_mhz, de25/ip_core)
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_2, outclk_1, outclk_0} = {~refclk, refclk, refclk};
assign locked = ~rst;
endmodule
module de25_pll_vid_alt(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
assign {outclk_2, outclk_1, outclk_0} = {~refclk, refclk, refclk};
assign locked = ~rst;
endmodule
module mm_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, output wire outclk);
assign outclk = clkselect ? inclk1x : inclk0x;
endmodule
