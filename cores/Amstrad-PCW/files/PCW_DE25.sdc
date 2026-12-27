# SPDX-License-Identifier: GPL-3.0-or-later
# The Amstrad PCW core's constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip). The core has one clock,
# de25_pll_core's outclk0 (64 MHz); outclk1 is SDRAM_CLK only. The core makes no clock of its own, and PCW.sdc has no exception.

# the PLL's locked output is asynchronous: the first of two flops samples it, in the core and in the SDRAM controller
foreach pcw_p {{*|emu|lock_s[0]} {*|emu|pcw_core|sdram|init_s[0]}} {
	set pcw_r [get_registers -nowarn $pcw_p]
	if {[get_collection_size $pcw_r] > 0} {
		set_false_path -to $pcw_r
	} else {
		post_message -type critical_warning "PCW_DE25.sdc: no register $pcw_p: its constraint is not applied"
	}
}
