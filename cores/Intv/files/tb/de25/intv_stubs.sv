// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-ins for the IP tb/de25/intv_top.sh has no source for: the two IOPLLs (de25/core_mhz, de25/vid_mhz) and the
// clock selector (de25/ip_core/intv_clkmux.ip). For elaboration alone; tb/de25/intv_clksw_tb.sv has timed ones.
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign locked   = ~rst;
endmodule

module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign locked   = ~rst;
endmodule

module intv_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, output wire outclk);
assign outclk = clkselect ? inclk1x : inclk0x;
endmodule
