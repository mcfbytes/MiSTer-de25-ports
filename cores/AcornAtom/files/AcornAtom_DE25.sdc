# SPDX-License-Identifier: GPL-3.0-or-later
# AcornAtom.sdc for the DE25-Nano, read after the shell's: the CPU side (32 MHz, de25_pll_core) and the 6847 side
# (42.95 MHz, de25_pll_vid) are asynchronous, as on the DE10. The shell's files keep both apart from its own clocks.
set atom_cpu [get_clocks -nowarn {*|emu|pll_cpu|pll_core|de25_pll_core_outclk*}]
set atom_vid [get_clocks -nowarn {*|emu|pll|pll_vid|de25_pll_vid_outclk*}]
if {[get_collection_size $atom_cpu] == 0 || [get_collection_size $atom_vid] == 0} {
	post_message -type critical_warning "AcornAtom_DE25.sdc: no clock *|emu|pll_cpu|pll_core|de25_pll_core_outclk* or *|emu|pll|pll_vid|de25_pll_vid_outclk*"
} else {
	set_clock_groups -asynchronous -group $atom_cpu -group $atom_vid
}
