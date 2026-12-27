// SPDX-License-Identifier: GPL-3.0-or-later
// This core's PLLs and clock selector for mlc_top.sh, in the shapes de25/ip/make-ip.sh gives them; the framework's stub
// of de25_pll_core has one output.
`default_nettype none
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign outclk_2 = refclk & ~rst;
assign locked   = ~rst;
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk & ~rst;
assign locked   = ~rst;
endmodule
module de25_pll_vid_alt(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk & ~rst;
assign locked   = ~rst;
endmodule
module de25_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, input wire ena, output wire outclk);
assign outclk = (clkselect ? inclk1x : inclk0x) & ena;
endmodule
`default_nettype wire
