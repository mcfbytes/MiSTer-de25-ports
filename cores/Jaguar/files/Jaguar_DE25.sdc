# SPDX-License-Identifier: GPL-3.0-or-later
# The Jaguar core's constraints on the DE25-Nano (Jaguar.sdc's, with this board's needs): read after the shell's.
# Core clocks: *|emu|pll|pll_core|de25_pll_core_outclk0 (everything) and outclk1 (SDRAM_CLK only), one VCO.
# No multicycle: upstream has none, so every path is timed at 9.40 ns (de25/NOTES.md, "Timing").

proc jag_regs {pat what} {
	set r [get_registers -nowarn $pat]
	if {[get_collection_size $r] == 0} {
		post_message -type critical_warning "Jaguar_DE25.sdc: no register $pat ($what): its constraint is not applied"
	}
	return $r
}

# The Numstick option bit is set from the OSD and stays put; its paths into the video are not timed (as Jaguar.sdc).
set_false_path -from [jag_regs {*hps_io|status[85]*} "Numstick option"]

# the PLL's locked output, two flops into clk_ram: the first flop samples an asynchronous signal
set_false_path -to [jag_regs {*|emu|sdram_lock[0]} "SDRAM init synchroniser"]
