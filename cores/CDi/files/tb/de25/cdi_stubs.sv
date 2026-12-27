// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/cdi_top.sh's stand-in for the core's IOPLL (de25/core_mhz): the ports only, no frequencies.
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire outclk_3, output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign outclk_2 = refclk & ~rst;
assign outclk_3 = refclk & ~rst;
assign locked   = ~rst;
endmodule
