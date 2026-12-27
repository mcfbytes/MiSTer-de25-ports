# SPDX-License-Identifier: GPL-3.0-or-later
# The CoCo3 core's constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip). The clocks and the cut
# between them and the shell's are the framework's (de25.sdc, de25_lw.sdc). What the DE10's rtl/CoCo3FPGA.sdc had is in
# de25/sdc_disposition. Core clocks: de25_pll_core outclk0 114.5 MHz, 1 clk_sys, 2 CLK_14, 3 SDRAM_CLK only.
# Most registers are on clk_sys's falling edge, so many paths have half its period, 8.73 ns: nothing is relaxed here.

# first flops of the synchronisers: the PLL's locked and the shell's reset, and the clock setting's toggle
foreach coco3_p {{*|emu|coco3_sdram|init_s[0]} {*|emu|coco3|CC3_rtc|rtc_s[0]}} {
	set coco3_r [get_registers -nowarn $coco3_p]
	if {[get_collection_size $coco3_r] == 1} {
		set_false_path -to $coco3_r
	} else {
		post_message -type critical_warning "CoCo3_DE25.sdc: [get_collection_size $coco3_r] registers match $coco3_p, 1 expected: its constraint is not applied"
	}
}
