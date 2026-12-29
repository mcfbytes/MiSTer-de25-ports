# SPDX-License-Identifier: GPL-3.0-or-later
# The Gamate core's own constraint on the DE25-Nano, read after the shell's (de25/files_de25.qip).

# the PLL's locked output is asynchronous: the first of two flops in de25/rtl/gamate_sdram.sv samples it
set gam_init [get_registers -nowarn {*|emu|cart_rom|init_s[0]}]
if {[get_collection_size $gam_init] > 0} {
	set_false_path -to $gam_init
} else {
	post_message -type critical_warning "Gamate_DE25.sdc: no register *|emu|cart_rom|init_s\[0\]: the PLL's locked is timed as data"
}
