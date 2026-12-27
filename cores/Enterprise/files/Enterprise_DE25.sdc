# SPDX-License-Identifier: GPL-3.0-or-later
# The Enterprise core's constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip): the machine (32 MHz and the
# SDRAM's 96 MHz, de25_pll_core) and Nick (56.94 MHz, de25_pll_vid) are asynchronous. The shell's files keep both apart from its own.
set ep_sys [get_clocks -nowarn {*|emu|pll32|pll_core|de25_pll_core_outclk*}]
set ep_vid [get_clocks -nowarn {*|emu|pll|pll_vid|de25_pll_vid_outclk*}]
if {[get_collection_size $ep_sys] == 0 || [get_collection_size $ep_vid] == 0} {
	post_message -type critical_warning "Enterprise_DE25.sdc: no clock *|emu|pll32|pll_core|de25_pll_core_outclk* or *|emu|pll|pll_vid|de25_pll_vid_outclk*"
} else {
	set_clock_groups -asynchronous -group $ep_sys -group $ep_vid
}

# the PLLs' locked outputs and RESET are asynchronous: the first of two flops samples them
set ep_pwr [get_registers -nowarn {*|emu|pwr_s[0]}]
if {[get_collection_size $ep_pwr] > 0} {
	set_false_path -to $ep_pwr
} else {
	post_message -type critical_warning "Enterprise_DE25.sdc: no register *|emu|pwr_s\[0\]: its constraint is not applied"
}
