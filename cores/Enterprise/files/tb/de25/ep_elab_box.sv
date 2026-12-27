// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/ep_elab.sh: this core's two PLLs as empty boxes with the ports of de25/core_mhz and de25/vid_mhz
(* blackbox *) module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1,
	output wire outclk_2, output wire locked);
endmodule
(* blackbox *) module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
endmodule
