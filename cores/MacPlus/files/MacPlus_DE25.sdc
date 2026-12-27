# SPDX-License-Identifier: GPL-3.0-or-later
# The MacPlus core's own constraints on the DE25-Nano, read after the shell's: rtl/fx68k/fx68k.sdc with this board's names
# (its *fx68k:* patterns name nothing in Quartus Prime Pro). Upstream has no other SDC.
# de25_pll_core's outclk0 clk_mem, outclk1 clk_sys (half of it) and outclk2 (SDRAM_CLK only) come from one VCO.
# The SDRAM's requests and data cross between clk_sys and clk_mem with no synchroniser: never cut the two apart.
if {[get_collection_size [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]] != 3} {
	post_message -type critical_warning "MacPlus_DE25.sdc: not three clocks *|emu|pll|pll_core|de25_pll_core_outclk*"
}

# mac_mc FROM TO: two clocks between two register patterns; a pattern that names nothing is reported
proc mac_mc {from to} {
	set f [get_keepers -nowarn $from]
	set t [get_keepers -nowarn $to]
	if {[get_collection_size $f] == 0 || [get_collection_size $t] == 0} {
		post_message -type critical_warning "MacPlus_DE25.sdc: no keeper $from or $to: its multicycle is not applied"
		return
	}
	set_multicycle_path -start -setup -from $f -to $t 2
	set_multicycle_path -start -hold  -from $f -to $t 1
}
mac_mc {*|emu|fx68k|Ir[*]} {*|emu|fx68k|microAddr[*]}
mac_mc {*|emu|fx68k|Ir[*]} {*|emu|fx68k|nanoAddr[*]}
mac_mc {*|emu|fx68k|nanoLatch[*]} {*|emu|fx68k|excUnit|alu|pswCcr[*]}
mac_mc {*|emu|fx68k|excUnit|alu|oper[*]} {*|emu|fx68k|excUnit|alu|pswCcr[*]}

# the PLL's locked is asynchronous: the first of two flops samples it, in clk_sys (MacPlus.sv)
set mac_lock [get_registers -nowarn {*|emu|lock_s[0]}]
if {[get_collection_size $mac_lock] > 0} {
	set_false_path -to $mac_lock
} else {
	post_message -type critical_warning "MacPlus_DE25.sdc: no register *|emu|lock_s\[0\]: the PLL's locked is timed as data"
}
