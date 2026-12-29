# SPDX-License-Identifier: GPL-3.0-or-later
# The Mega CD core's constraints on the DE25-Nano (MegaCD.sdc and rtl/FX68K/fx68k.sdc with this board's names), read
# after the shell's. Two clock families reach the core through the region selectors (de25/rtl/pll.sv):
#   PAL  de25_pll_core outclk0 clk_ram, outclk1 clk_sys, outclk2 the SDRAM clock (cascade, de25/core_up)
#   NTSC de25_pll_vid  outclk0 clk_ram, outclk1 clk_sys, outclk2 the SDRAM clock (de25/vid_mhz)
# Each family is one VCO, timed as the DE10's one pll; the two never run at once (logically exclusive).

proc mcd_clk {fam n what} {
	if {$fam eq "pal"} { set p "*|emu|pll|pll_core|de25_pll_core_outclk$n" } else { set p "*|emu|pll|pll_vid|de25_pll_vid_outclk$n" }
	set c [get_clocks -nowarn $p]
	if {[get_collection_size $c] != 1} {
		post_message -type critical_warning "MegaCD_DE25.sdc: [get_collection_size $c] clocks match $p ($what), 1 expected"
	}
	return $c
}
proc mcd_keep {pat what} {
	set k [get_keepers -nowarn $pat]
	if {[get_collection_size $k] == 0} {
		post_message -type critical_warning "MegaCD_DE25.sdc: no keeper $pat ($what): its constraint is not applied"
	}
	return $k
}
# mcd_mc FROM TO SETUP: a multicycle between two keeper patterns (hold = SETUP - 1) in periods of the source clock
proc mcd_mc {from to setup what} {
	set f [mcd_keep $from "$what, from"]
	set t [mcd_keep $to "$what, to"]
	if {[get_collection_size $f] > 0 && [get_collection_size $t] > 0} {
		set_multicycle_path -from $f -to $t -setup $setup
		set_multicycle_path -from $f -to $t -hold [expr {$setup - 1}]
	}
}

foreach fam {pal ntsc} {
	set mcd_ram($fam) [mcd_clk $fam 0 "$fam clk_ram"]
	set mcd_sys($fam) [mcd_clk $fam 1 "$fam clk_sys"]
	set mcd_sdr($fam) [mcd_clk $fam 2 "$fam SDRAM clock"]
}
if {[get_collection_size $mcd_ram(pal)] > 0 && [get_collection_size $mcd_ram(ntsc)] > 0} {
	set_clock_groups -logically_exclusive \
		-group [get_clocks {*|emu|pll|pll_core|de25_pll_core_outclk*}] \
		-group [get_clocks {*|emu|pll|pll_vid|de25_pll_vid_outclk*}]
}

# MegaCD.sdc: Hq2x, four periods; its enables and its write pulses with what they write last one clock, so those stay at one
set mcd_hq [mcd_keep {*Hq2x*} "Hq2x"]
if {[get_collection_size $mcd_hq] > 0} {
	set_multicycle_path -to $mcd_hq -setup 4
	set_multicycle_path -to $mcd_hq -hold 3
	foreach k {{*|sd|ce_x4i*} {*|sd|ce_x4o*} {*|Hq2x|wr*}} {
		set f [mcd_keep $k "one-clock sources in Hq2x"]
		if {[get_collection_size $f] > 0} {
			set_multicycle_path -from $f -to $mcd_hq -setup 1
			set_multicycle_path -from $f -to $mcd_hq -hold 0
		}
	}
}
# MegaCD.sdc's other line, clk_ram into the scaler at four periods, is left out on purpose: it also covers one-clock
# paths (i_ce, i_push, i_wr). One period is the safe side (de25/NOTES.md, "Constraints").

# rtl/FX68K/fx68k.sdc, both 68000s. Its *fx68k:* entity prefix names nothing under Quartus Prime Pro: the instances
# are gen|M68K and MCD|S68K|P68K, and only they have these registers.
mcd_mc {*|Ir[*]} {*|microAddr[*]} 2 "fx68k Ir to microAddr"
mcd_mc {*|Ir[*]} {*|nanoAddr[*]} 2 "fx68k Ir to nanoAddr"
mcd_mc {*|nanoLatch[*]} {*|excUnit|alu|pswCcr[*]} 2 "fx68k nanoLatch to pswCcr"
mcd_mc {*|excUnit|alu|oper[*]} {*|excUnit|alu|pswCcr[*]} 2 "fx68k ALU operand to pswCcr"

# DE25 only: the region state machine and the SDRAM controller take each other's levels through two flops
set mcd_rs [get_registers -nowarn {*|emu|pll|s_park[0] *|emu|pll|s_want[0] *|emu|pll|ts?[0]}]
if {[get_collection_size $mcd_rs] > 0} { set_false_path -to $mcd_rs }
set mcd_qs [get_registers -nowarn {*|emu|sdram|q_s[0] *|emu|sdram|init_s[0]}]
if {[get_collection_size $mcd_qs] > 0} { set_false_path -to $mcd_qs }
