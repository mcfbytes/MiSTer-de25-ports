# SPDX-License-Identifier: GPL-3.0-or-later
# The Sinclair QL core's constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip). The core has one clock,
# de25_pll_core's outclk0 (84 MHz); outclk1 is SDRAM_CLK only. Its clock enables are registers on the falling edge, so
# every path from them has half a clock. QL.sdc's two exceptions are not here: de25/NOTES.md, "Timing constraints".

# ql_mc FROM TO: two clocks between two register patterns; a pattern that names nothing is reported
proc ql_mc {from to} {
	set f [get_keepers -nowarn $from]
	set t [get_keepers -nowarn $to]
	if {[get_collection_size $f] == 0 || [get_collection_size $t] == 0} {
		post_message -type critical_warning "QL_DE25.sdc: no keeper $from or $to: its multicycle is not applied"
		return
	}
	set_multicycle_path -start -setup -from $f -to $t 2
	set_multicycle_path -start -hold  -from $f -to $t 1
}

# fx68k's own exceptions, all four pairs of its author's file (rtl/fx68k/fx68k.sdc has two). True at every CPU speed here,
# Full included: the registers load three or four enables apart, and an enable comes at most once a clock.
ql_mc {*|emu|fx68k|Ir[*]} {*|emu|fx68k|microAddr[*]}
ql_mc {*|emu|fx68k|Ir[*]} {*|emu|fx68k|nanoAddr[*]}
ql_mc {*|emu|fx68k|nanoLatch[*]} {*|emu|fx68k|excUnit|alu|pswCcr[*]}
ql_mc {*|emu|fx68k|excUnit|alu|oper[*]} {*|emu|fx68k|excUnit|alu|pswCcr[*]}

# the PLL's locked output and RESET are asynchronous: the first of two flops samples them, here and in the SDRAM controller
foreach ql_p {{*|emu|run_s[0]} {*|emu|sdram|init_s[0]}} {
	set ql_r [get_registers -nowarn $ql_p]
	if {[get_collection_size $ql_r] > 0} {
		set_false_path -to $ql_r
	} else {
		post_message -type critical_warning "QL_DE25.sdc: no register $ql_p: its constraint is not applied"
	}
}
