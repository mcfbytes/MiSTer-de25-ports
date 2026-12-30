# SPDX-License-Identifier: GPL-3.0-or-later
# Suna8bit's own constraints on the DE25-Nano, read after the shell's. clk_sys (24 MHz), clk_video (48 MHz) and the SDRAM
# clock are outputs of one IOPLL and stay timed against each other: suna8_video_cdc's bundle relies on it.

# the PLL's locked output, two flops into clk_sys: the first flop samples an asynchronous signal
set suna8_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $suna8_lock] == 0} {
	post_message -type critical_warning "Suna8bit_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $suna8_lock
}
