# SPDX-License-Identifier: GPL-3.0-or-later
# The Amstrad CPC core's constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip). The core has one clock,
# de25_pll_core's outclk0 (64 MHz); outclk1 is SDRAM_CLK only. The core makes no clock of its own.
# Amstrad.sdc's multicycle lines for the floppy controller are left out of the first fit: without them its paths are held to
# one clock, which is stricter (de25/NOTES.md, "Timing constraints", has the text to add if it is needed).

# the PLL's locked output is asynchronous: the first of two flops samples it, in the core and in the SDRAM controller
foreach cpc_p {{*|emu|lock_s[0]} {*|emu|sdram|init_s[0]}} {
	set cpc_r [get_registers -nowarn $cpc_p]
	if {[get_collection_size $cpc_r] > 0} {
		set_false_path -to $cpc_r
	} else {
		post_message -type critical_warning "Amstrad_DE25.sdc: no register $cpc_p: its constraint is not applied"
	}
}
