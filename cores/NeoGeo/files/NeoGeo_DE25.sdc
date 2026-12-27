# SPDX-License-Identifier: GPL-3.0-or-later
# The Neo Geo core's own constraints on the DE25-Nano (NeoGeo.sdc and rtl/cpu/FX68K/fx68k.sdc with this board's names;
# de25/NOTES.md, "Clocks"), read after the shell's. Two clock families reach the core through de25/rtl/pll.sv:
#   AES, CD  de25_pll_core outclk0 CLK_96M, outclk1 CLK_48M, outclk2 the SDRAM clock (cascade, de25/core_up)
#   MVS      de25_pll_vid  outclk0 CLK_96M, outclk1 CLK_48M, outclk2 the SDRAM clock (de25/vid_mhz)
# Each family is one VCO, timed as the DE10's one pll; the two never run at once (logically exclusive).

proc ng_clk {p what} {
	set c [get_clocks -nowarn $p]
	if {[get_collection_size $c] != 1} {
		post_message -type critical_warning "NeoGeo_DE25.sdc: [get_collection_size $c] clocks match $p ($what), 1 expected"
	}
	return $c
}
proc ng_keep {pat what} {
	set k [get_keepers -nowarn $pat]
	if {[get_collection_size $k] == 0} {
		post_message -type critical_warning "NeoGeo_DE25.sdc: no keeper $pat ($what): its constraint is not applied"
	}
	return $k
}
# ng_mc FROM TO: a two-cycle path between two keeper patterns, in cycles of the launching clock (fx68k.sdc's -start)
proc ng_mc {from to what} {
	set f [ng_keep $from "$what, from"]
	set t [ng_keep $to "$what, to"]
	if {[get_collection_size $f] > 0 && [get_collection_size $t] > 0} {
		set_multicycle_path -start -setup 2 -from $f -to $t
		set_multicycle_path -start -hold 1  -from $f -to $t
	}
}

foreach n {0 1 2} w {CLK_96M CLK_48M {the SDRAM clock}} {
	ng_clk "*|emu|pll|pll_core|de25_pll_core_outclk$n" "AES $w"
	ng_clk "*|emu|pll|pll_vid|de25_pll_vid_outclk$n" "MVS $w"
}
if {[get_collection_size [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]] > 0 &&
    [get_collection_size [get_clocks -nowarn {*|emu|pll|pll_vid|de25_pll_vid_outclk*}]] > 0} {
	set_clock_groups -logically_exclusive \
		-group [get_clocks {*|emu|pll|pll_core|de25_pll_core_outclk*}] \
		-group [get_clocks {*|emu|pll|pll_vid|de25_pll_vid_outclk*}]
}

# NeoGeo.sdc: the cartridge's configuration word is static while the game runs
set ng_cfg [ng_keep {*|emu|cfg[*]} "cartridge configuration"]
if {[get_collection_size $ng_cfg] > 0} { set_false_path -from $ng_cfg }

# NeoGeo.sdc: the Z80's registers move only on its 4 MHz enables; two cycles of the receiving clock
set ng_z80 [ng_keep {*|emu|Z80CPU|*} "Z80"]
if {[get_collection_size $ng_z80] > 0} {
	set_multicycle_path -from $ng_z80 -setup 2
	set_multicycle_path -from $ng_z80 -hold 1
}

# rtl/cpu/FX68K/fx68k.sdc (its *fx68k:* entity prefix names nothing under Quartus Prime Pro; the instance is FX68K)
ng_mc {*|FX68K|Ir[*]} {*|FX68K|microAddr[*]} "fx68k Ir to microAddr"
ng_mc {*|FX68K|Ir[*]} {*|FX68K|nanoAddr[*]} "fx68k Ir to nanoAddr"
ng_mc {*|nanoLatch[*]} {*|excUnit|alu|pswCcr[*]} "fx68k nanoLatch to pswCcr"
ng_mc {*|excUnit|alu|oper[*]} {*|excUnit|alu|pswCcr[*]} "fx68k ALU operand to pswCcr"

# DE25 only: levels sampled across domains through two flops, both ways between the clock switch and the core
set ng_rs [get_registers -nowarn {*|emu|pll|s_park[0] *|emu|pll|s_idle[0] *|emu|pll|s_want[0] *|emu|pll|ts?[0]}]
if {[get_collection_size $ng_rs] > 0} { set_false_path -to $ng_rs }
set ng_qs [get_registers -nowarn {*|emu|*quiesce_s[0] *|emu|ram1|init_s[0]}]
if {[get_collection_size $ng_qs] > 0} { set_false_path -to $ng_qs }
