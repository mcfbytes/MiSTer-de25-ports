// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/ngpc_top.sh: the core's PLL with the ports de25/core_up gives it (the framework's stand-in has one output)
module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire outclk_1,
                     output wire outclk_2, output wire locked);
assign outclk_0 = refclk;
assign outclk_1 = refclk;
assign outclk_2 = ~refclk;
assign locked   = ~rst & permit_cal;
endmodule
