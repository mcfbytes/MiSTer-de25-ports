# SPDX-License-Identifier: GPL-3.0-or-later
# Gameboy.sdc for the DE25-Nano, read after the shell's constraints. de25_pll_core: outclk0 clk_ram (also CLK_VIDEO),
# outclk1 clk_sys, outclk2 SDRAM_CLK's phase of clk_ram. Reasons: de25/NOTES.md, "Constraints".

proc gb_col {get pat} {
	set c [$get -nowarn $pat]
	if {[get_collection_size $c] == 0} {
		post_message -type critical_warning "Gameboy_DE25.sdc: nothing matches $pat: its constraint is not applied"
	}
	return $c
}

set gb_sys [gb_col get_clocks {*|emu|pll|pll_core|de25_pll_core_outclk1}]

# SDRAM read data: they change on a clk_sys edge only, so clk_sys takes them two or more clk_ram later (tb/de25/gb_sdram.sh
# and gb_core.sh check it; sdram_refresh in Gameboy.sv is part of it). Gameboy.sdc gives it to every clk_ram register
set gb_rd [gb_col get_registers {*|emu|sdram|ch0_dout[*] *|emu|sdram|ch1_dout[*]}]

if {[get_collection_size $gb_sys] > 0 && [get_collection_size $gb_rd] > 0} {
	set_multicycle_path -from $gb_rd -rise_to $gb_sys -start -setup 2
	set_multicycle_path -from $gb_rd -rise_to $gb_sys -start -hold 1
}

# Not here: Gameboy.sdc's two clocks for every path from the PPU. In fast forward, and into the falling-edge
# interrupt registers, those paths have one clock or half of one (de25/NOTES.md, "Constraints").

# the PLL's lock, asynchronous, into the first of two flops
set_false_path -to [gb_col get_registers {*|emu|sdram_init_sr[0]}]
