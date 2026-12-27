# SPDX-License-Identifier: GPL-3.0-or-later
# The Pokemon Mini core's timing exceptions on the DE25-Nano (de25/NOTES.md, "Timing"). pokemon_mini.sdc has none to port.
# clk_ram and clk_sys come from one PLL: every crossing between them is timed, 6.25 ns at the closest.

proc pm_regs {pat what} {
	set r [get_registers -nowarn $pat]
	if {[get_collection_size $r] == 0} {
		post_message -type critical_warning "PokemonMini_DE25.sdc: no register $pat ($what): its constraint is not applied"
	}
	return $r
}

# the PLL's locked output, two flops into clk_ram: the first flop samples an asynchronous signal
set_false_path -to [pm_regs {*|emu|cartridge_rom|init_s[0]} "SDRAM init synchroniser"]

# the ALU's operands (the divider is behind them) load on a CPU enable, and every register behind them loads on the
# next one or later: 500 ns. Two clocks are asked for in place of the half and whole clocks between their edges.
foreach f {alu_A alu_B} {
	set r [pm_regs "*|emu|minx|cpu|${f}\[*\]*" $f]
	if {[get_collection_size $r] > 0} {
		set_multicycle_path -from $r -setup 2
		set_multicycle_path -from $r -hold 1
	}
}
