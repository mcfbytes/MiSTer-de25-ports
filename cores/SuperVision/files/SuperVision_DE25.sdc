# SPDX-License-Identifier: GPL-3.0-or-later
# Read after the shell's. The clk_ram (64 MHz) and clk_sys (16 MHz) crossings have no exception on purpose: each is
# timed at one clk_ram period (de25/NOTES.md, "Timing").

# the PLL's locked output, two flops into clk_ram (de25/rtl/sdram_a5.sv): the first flop samples an asynchronous signal
set sv_init [get_registers -nowarn {*|emu|cart_rom|init_s[0]}]
if {[get_collection_size $sv_init] > 0} {
	set_false_path -to $sv_init
} else {
	post_message -type critical_warning "SuperVision_DE25.sdc: no register *|emu|cart_rom|init_s\[0\]: its false path is not applied"
}
