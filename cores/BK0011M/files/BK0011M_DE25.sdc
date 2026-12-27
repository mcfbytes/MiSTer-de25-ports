# SPDX-License-Identifier: GPL-3.0-or-later
# The BK0011M core's own constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip). The core's clocks are
# de25_pll_core's: outclk0 96 MHz, outclk1 48 MHz (video), outclk2 SDRAM_CLK only. This file creates none.

proc bk_false {way pat what} {
	set r [get_registers -nowarn $pat]
	if {[get_collection_size $r] == 0} {
		post_message -type critical_warning "BK0011M_DE25.sdc: no register $pat ($what): its constraint is not applied"
	} else {
		set_false_path $way $r
	}
}

# from BK0011M.sdc: the model changes only while the machine is held in reset
bk_false -from {*|emu|bk0010} "BK0010 or BK0011M"
# the PLL's locked output is asynchronous: the first of two flops in de25/rtl/sdram_a5.sv samples it
bk_false -to {*|emu|memory|ram|init_s[0]} "PLL locked"
