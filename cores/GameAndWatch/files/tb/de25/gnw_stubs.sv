// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-ins for the elaboration of de25_top (gnw_top.sh): the core's two IOPLLs with the ports de25/ip/make-ip.sh gives
// them from de25/core_up and de25/vid_mhz.
module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire outclk_1,
	output wire locked);
assign outclk_0 = refclk & ~rst & permit_cal;
assign outclk_1 = refclk & ~rst & permit_cal;
assign locked   = ~rst;
endmodule

module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk & ~rst;
assign locked   = ~rst;
endmodule
