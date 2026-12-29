# SPDX-License-Identifier: GPL-3.0-or-later
# The Atari Lynx core's own constraint on the DE25-Nano, read after the shell's. AtariLynx.sdc constrains nothing.
# The PLL's locked output is asynchronous: rtl/sdram.sv takes it into the 64 MHz clock through two flops.
set lynx_init [get_registers -nowarn {*|emu|sdram|sdram_init_sr[0]}]
if {[get_collection_size $lynx_init] == 1} {
	set_false_path -to $lynx_init
} else {
	post_message -type critical_warning "AtariLynx_DE25.sdc: [get_collection_size $lynx_init] registers match *|emu|sdram|sdram_init_sr\[0\], 1 expected"
}
