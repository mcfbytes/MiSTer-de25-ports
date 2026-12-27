// SPDX-License-Identifier: GPL-3.0-or-later
// The core IOPLL's stand-in for ws_top.sh: three outputs and permit_cal, where the framework's stub has one output.
`default_nettype none
module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire outclk_1,
	output wire outclk_2, output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign outclk_2 = refclk & ~rst;
assign locked   = ~rst & permit_cal;
endmodule
`default_nettype wire
