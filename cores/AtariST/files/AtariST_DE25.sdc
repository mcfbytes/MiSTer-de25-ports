# SPDX-License-Identifier: GPL-3.0-or-later
# The AtariST core's own constraints on the DE25-Nano, read after the shell's (AtariST.sdc and rtl/fx68k/fx68k.sdc with
# this board's names; what was left out, and why: de25/NOTES.md, "Constraints").
# de25_pll_core's outclk0 clk_96, outclk1 clk_32 (a third of it) and outclk2 (SDRAM_CLK only) come from one VCO.
# Requests and data cross between clk_32 and clk_96 with no synchroniser: never cut the two apart.
if {[get_collection_size [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]] != 3} {
	post_message -type critical_warning "AtariST_DE25.sdc: not three clocks *|emu|pll|pll_core|de25_pll_core_outclk*"
}

# st_mc FROM TO: two clocks of the source between two register patterns; a pattern that names nothing is reported
proc st_mc {from to} {
	set f [get_keepers -nowarn $from]
	set t [get_keepers -nowarn $to]
	if {[get_collection_size $f] == 0 || [get_collection_size $t] == 0} {
		post_message -type critical_warning "AtariST_DE25.sdc: no keeper $from or $to: its multicycle is not applied"
		return
	}
	set_multicycle_path -start -setup -from $f -to $t 2
	set_multicycle_path -start -hold  -from $f -to $t 1
}

# rtl/fx68k/fx68k.sdc
st_mc {*|emu|fx68k|Ir[*]} {*|emu|fx68k|microAddr[*]}
st_mc {*|emu|fx68k|Ir[*]} {*|emu|fx68k|nanoAddr[*]}
st_mc {*|emu|fx68k|nanoLatch[*]} {*|emu|fx68k|excUnit|alu|pswCcr[*]}
st_mc {*|emu|fx68k|excUnit|alu|oper[*]} {*|emu|fx68k|excUnit|alu|pswCcr[*]}

# AtariST.sdc, clk_96 to clk_32, only where the frame proves it: the word a request asked for is in dout or rom_dout
# two clk_96 before the next clk_32 edge (sdram.v: written at t 6)
set st_clk32 [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
foreach r {{*|emu|sdram|dout[*]} {*|emu|sdram|rom_dout[*]}} {
	set f [get_keepers -nowarn $r]
	if {[get_collection_size $f] == 0 || [get_collection_size $st_clk32] == 0} {
		post_message -type critical_warning "AtariST_DE25.sdc: no $r or no clk_32: its multicycle is not applied"
		continue
	}
	set_multicycle_path -start -setup -from $f -to $st_clk32 2
	set_multicycle_path -start -hold  -from $f -to $st_clk32 1
}

# the PLL's locked output and the shell's RESET, two flops into clk_32 (AtariST.sv): the first samples both asynchronously
set_false_path -to [get_registers -nowarn {*|emu|init_sr[0]}]
