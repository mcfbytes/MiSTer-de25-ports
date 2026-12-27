# SPDX-License-Identifier: GPL-3.0-or-later
# The ChannelF core's own constraint on the DE25-Nano, read after the shell's (de25/files_de25.qip). Upstream has no SDC.

# the PLL's locked output sets chf_core's 16-flop reset pipe asynchronously; clk_sys releases it. Only the set is cut
if {[get_collection_size [get_registers -nowarn {*|emu|chf_core|vreset_na[*]}]] == 0} {
	post_message -type critical_warning "ChannelF_DE25.sdc: no register *|emu|chf_core|vreset_na: the PLL's locked is timed"
} else {
	set_false_path -to [get_pins -compatibility_mode {*|emu|chf_core|vreset_na[*]|clrn}]
}
