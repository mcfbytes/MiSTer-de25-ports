# SPDX-License-Identifier: GPL-3.0-or-later
# 3DO.sdc for the DE25-Nano (de25/NOTES.md, "SDC"), read after the shell's. de25_pll_core gives clk_sys, clk_mem, the
# SDRAM's clock and clk_vid (outclk0 to 3). The false path into MATH_M is not ported: the divider is registered here.

# clk_vid comes from the core's own PLL here, from a second one on the DE10: the design crosses it as an unrelated clock
set p3do_core [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0 *|emu|pll|pll_core|de25_pll_core_outclk1 *|emu|pll|pll_core|de25_pll_core_outclk2}]
set p3do_vid  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk3}]
if {[get_collection_size $p3do_core] != 3 || [get_collection_size $p3do_vid] != 1} {
	post_message -type critical_warning "3DO_DE25.sdc: [get_collection_size $p3do_core] of 3 core clocks and [get_collection_size $p3do_vid] of 1 video clock found: clk_vid's crossings are timed as synchronous"
} else {
	set_clock_groups -asynchronous -group $p3do_core -group $p3do_vid
}

# the scandoubler's filter, as in 3DO.sdc; the core ties hq2x off, so there may be nothing left of it
set p3do_hq [get_registers -nowarn {*Hq2x*}]
if {[get_collection_size $p3do_hq] > 0} {
	set_multicycle_path -to $p3do_hq -setup 4
	set_multicycle_path -to $p3do_hq -hold 3
}

# the PLL's locked output, two flops into clk_mem: the first flop samples an asynchronous signal
set p3do_lk [get_registers -nowarn {*|emu|sdram1|lk[0]}]
if {[get_collection_size $p3do_lk] == 1} {
	set_false_path -to $p3do_lk
} else {
	post_message -type critical_warning "3DO_DE25.sdc: [get_collection_size $p3do_lk] registers match *|emu|sdram1|lk\[0\], 1 expected"
}
