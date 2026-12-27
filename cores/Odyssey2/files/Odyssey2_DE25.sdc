# SPDX-License-Identifier: GPL-3.0-or-later
# The Odyssey2 core's constraints on the DE25-Nano (de25/NOTES.md, "Clocks"). clk_sys is one of four fixed IOPLL outputs
# behind one selector (de25/rtl/pll.sv); only one runs the core at a time, so no path between two of them is timed.
# de25/de25_lw.sdc puts all of them in one group, asynchronous to CLK_50M and to the shell's clocks.
set o2_grp {}
foreach {o2_pll o2_what} {
	pll_vid|de25_pll_vid           "Odyssey2 and Odyssey3, 42.954545 MHz"
	pll_vid_alt|de25_pll_vid_alt   "G7000 and G7400, 35.46875 MHz"
	pll_vid_alt2|de25_pll_vid_alt2 "Jopac, 35.625 MHz"
	pll_core|de25_pll_core         "C52, 35.624 MHz"
} {
	set o2_c [get_clocks -nowarn "*|emu|pll|${o2_pll}_outclk*"]
	if {[get_collection_size $o2_c] == 1} {
		lappend o2_grp -group $o2_c
	} else {
		post_message -type critical_warning "Odyssey2_DE25.sdc: [get_collection_size $o2_c] clocks match *|emu|pll|${o2_pll}_outclk* ($o2_what), 1 expected"
	}
}
if {[llength $o2_grp] == 8} { set_clock_groups -logically_exclusive {*}$o2_grp }

# The IOPLLs' locked levels, each into two CLK_50M flops
set o2_lk [get_registers -nowarn {*|emu|pll|lk_s0[*]}]
if {[get_collection_size $o2_lk] == 4} {
	set_false_path -to $o2_lk
} else {
	post_message -type critical_warning "Odyssey2_DE25.sdc: [get_collection_size $o2_lk] registers match *|emu|pll|lk_s0\[*\], 4 expected"
}
