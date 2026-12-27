# SPDX-License-Identifier: GPL-3.0-or-later
# The Virtual Boy core's constraints on the DE25-Nano: VirtualBoy.sdc's with this board's names, read after the shell's.
#   *|emu|pll|pll_core|de25_pll_core_outclk<n>   n = 0 clk_sys (40 MHz), 1 clk_ram (80 MHz), 2 the SDRAM chip's clock
# The three share one VCO, so the cartridge path crosses between 40 and 80 MHz with plain related-clock paths.
# VirtualBoy.sdc's CPU clock-enable multicycle is left out of the first fit: without it the CPU's paths are held to one
# clk_sys period, which is stricter and cannot be wrong (de25/NOTES.md, "Timing constraints", has the text to add).

proc vb_clk {n what} {
	set c [get_clocks -nowarn "*|emu|pll|pll_core|de25_pll_core_outclk$n"]
	if {[get_collection_size $c] != 1} {
		post_message -type critical_warning "VirtualBoy_DE25.sdc: [get_collection_size $c] clocks match *|emu|pll|pll_core|de25_pll_core_outclk$n ($what), 1 expected"
	}
	return $c
}
proc vb_regs {pat what} {
	set r [get_registers -nowarn $pat]
	if {[get_collection_size $r] == 0} {
		post_message -type critical_warning "VirtualBoy_DE25.sdc: no register $pat ($what): its constraint is not applied"
	}
	return $r
}

vb_clk 0 clk_sys
vb_clk 1 clk_ram
vb_clk 2 SDRAM_CLK

# the PLL's locked output, two flops into clk_sys (VirtualBoy.sv): the first flop samples an asynchronous signal
set vb_lock [vb_regs {*|emu|pll_locked_s[0]} "the PLL lock synchroniser"]
if {[get_collection_size $vb_lock] > 0} { set_false_path -to $vb_lock }
