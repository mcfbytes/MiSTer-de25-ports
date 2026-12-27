# SPDX-License-Identifier: GPL-3.0-or-later
# The TI-99/4A core's own constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip). The core has one
# clock, de25_pll_core's outclk0; outclk1 is SDRAM_CLK only. Upstream has no SDC, so nothing is ported from one.

# the PLL's locked output is asynchronous: two synchronisers sample it, one in de25/rtl/sdram_a5.sv, one in Ti994a.sv
foreach col_name {*|emu|sdram|init_s[0] *|emu|locked_s[0]} {
	set col_lock [get_registers -nowarn $col_name]
	if {[get_collection_size $col_lock] > 0} {
		set_false_path -to $col_lock
	} else {
		post_message -type critical_warning "Ti994a_DE25.sdc: no register $col_name: the PLL's locked is timed as data"
	}
}

# the speech synthesiser's registers load on one clock in 84 (ce512 in tms5220_a5.vhd); 8 clocks are enough for its arithmetic
set col_speech [get_registers -nowarn {*|emu|console|speech|tms5220_b|SpeechSynth|* *|emu|console|speech|tms5220_b|speechsynth|*}]
if {[get_collection_size $col_speech] > 0} {
	set_multicycle_path -setup 8 -from $col_speech -to $col_speech
	set_multicycle_path -hold  7 -from $col_speech -to $col_speech
} else {
	post_message -type critical_warning "Ti994a_DE25.sdc: no register of the speech synthesiser found: its paths are timed at one clock"
}
