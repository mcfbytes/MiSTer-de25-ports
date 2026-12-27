# SPDX-License-Identifier: GPL-3.0-or-later
# The X68000 core's constraints on the DE25-Nano: X68000.sdc's and rtl/FX68K/fx68k.sdc's with this board's names, read
# after the shell's (de25/NOTES.md, "Timing constraints", says what became of each line).
#   *|emu|pll|pll_core|de25_pll_core_outclk<n>  n = 0 clk_ram (80 MHz), 1 clk_sys (40 MHz), 2 the SDRAM chip's clock,
#                                               3 the reference of the video PLL; one VCO
#   clk_scan: *|emu|video_clock|pll_vid|..., pll_vid_alt|..., pll_vid_alt2|... through one selector

proc x68k_clk {pat want what} {
	set c [get_clocks -nowarn $pat]
	if {[get_collection_size $c] != $want} {
		post_message -type critical_warning "X68000_DE25.sdc: [get_collection_size $c] clocks match $pat ($what), $want expected"
	}
	return $c
}
proc x68k_keep {pat what} {
	set k [get_keepers -nowarn -nocase $pat]
	if {[get_collection_size $k] == 0} {
		post_message -type critical_warning "X68000_DE25.sdc: no keeper $pat ($what): its constraint is not applied"
	}
	return $k
}
# x68k_mc FROM TO SETUP WHAT: a multicycle between two keeper patterns, "" for any; hold = SETUP - 1
proc x68k_mc {from to setup what} {
	set args {}
	if {$from ne ""} {
		set f [x68k_keep $from "$what, from"]
		if {[get_collection_size $f] == 0} { return }
		lappend args -from $f
	}
	if {$to ne ""} {
		set t [x68k_keep $to "$what, to"]
		if {[get_collection_size $t] == 0} { return }
		lappend args -to $t
	}
	set_multicycle_path {*}$args -end -setup $setup
	set_multicycle_path {*}$args -end -hold [expr {$setup - 1}]
}

set x68k_80  [x68k_clk {*|emu|pll|pll_core|de25_pll_core_outclk0} 1 clk_ram]
set x68k_40  [x68k_clk {*|emu|pll|pll_core|de25_pll_core_outclk1} 1 clk_sys]
set x68k_all [x68k_clk {*|emu|pll|pll_core|de25_pll_core_outclk*} 4 "the core PLL"]
set x68k_v0  [x68k_clk {*|emu|video_clock|pll_vid|de25_pll_vid_outclk0} 1 "15 and 24 kHz"]
set x68k_v1  [x68k_clk {*|emu|video_clock|pll_vid|de25_pll_vid_outclk1} 1 "768 dots"]
set x68k_v2  [x68k_clk {*|emu|video_clock|pll_vid_alt|de25_pll_vid_alt_outclk*} 1 "31 kHz"]
set x68k_v3  [x68k_clk {*|emu|video_clock|pll_vid_alt2|de25_pll_vid_alt2_outclk*} 1 "31 kHz at 60 Hz"]

# The scan-out clocks are asynchronous to the core's and never run on one network together.
if {[get_collection_size $x68k_all] > 0 && [get_collection_size $x68k_v0] > 0 && [get_collection_size $x68k_v1] > 0 &&
    [get_collection_size $x68k_v2] > 0 && [get_collection_size $x68k_v3] > 0} {
	set_clock_groups -asynchronous -group $x68k_all -group [get_clocks {*|emu|video_clock|pll_vid*}]
	set_clock_groups -logically_exclusive -group $x68k_v0 -group $x68k_v1 -group $x68k_v2 -group $x68k_v3
}

# X68000.sdc: two 80 MHz periods between the 80 and the 40 MHz clock, both ways
if {[get_collection_size $x68k_80] == 1 && [get_collection_size $x68k_40] == 1} {
	set_multicycle_path -from $x68k_80 -to $x68k_40 -start -setup 2
	set_multicycle_path -from $x68k_80 -to $x68k_40 -start -hold 1
	set_multicycle_path -from $x68k_40 -to $x68k_80 -end -setup 2
	set_multicycle_path -from $x68k_40 -to $x68k_80 -end -hold 1

	# DE25 only: the phase toggle of x68k_ram_a5.sv, one 80 MHz period
	set x68k_tg [x68k_keep {*|x68k_ph_tg} "the half-rate phase"]
	if {[get_collection_size $x68k_tg] > 0} {
		set_multicycle_path -from $x68k_tg -to $x68k_80 -end -setup 1
		set_multicycle_path -from $x68k_tg -to $x68k_80 -end -hold 0
	}
}

# X68000.sdc: two periods for the DMA controller's outputs and the CPU's inputs and outputs, clock-enabled units
x68k_mc {*|emu|X68K_top|DMA|*} "" 2 "DMA controller"
x68k_mc {*|emu|X68K_top|MPU|*} "" 2 "CPU outputs"
x68k_mc "" {*|emu|X68K_top|MPU|*} 2 "CPU inputs"
# DE25 only: the 40 MHz ports of the RAMs in x68k_ram_a5.sv sit on the 80 MHz clock. Upstream's two 40 MHz periods are
# four of these (50 ns): such a port takes an address, data or write at the 40 MHz edges only.
foreach x68k_f {{*|emu|X68K_top|DMA|*} {*|emu|X68K_top|MPU|*}} {
	foreach x68k_t {{*|half_ram|*} {*|half_a[*]} {*|half_d[*]} {*|half_n[*]} {*|half_p}} {
		x68k_mc $x68k_f $x68k_t 4 "CPU or DMA to a half-rate RAM port"
	}
}
# DE25 only: the text RAM takes requests and answers at every 80 MHz edge, so one such period both ways
set x68k_tv [x68k_keep {*|emu|X68K_top|TVRAM_DDR_I|*} "text RAM"]
if {[get_collection_size $x68k_tv] > 0 && [get_collection_size $x68k_40] == 1} {
	set_multicycle_path -from $x68k_40 -to $x68k_tv -end -setup 1
	set_multicycle_path -from $x68k_40 -to $x68k_tv -end -hold 0
	set_multicycle_path -from $x68k_tv -to $x68k_40 -start -setup 1
	set_multicycle_path -from $x68k_tv -to $x68k_40 -start -hold 0
	foreach x68k_f {{*|emu|X68K_top|DMA|*} {*|emu|X68K_top|MPU|*}} {
		set x68k_k [get_keepers -nowarn -nocase $x68k_f]
		if {[get_collection_size $x68k_k] > 0} {
			set_multicycle_path -from $x68k_k -to $x68k_tv -end -setup 1
			set_multicycle_path -from $x68k_k -to $x68k_tv -end -hold 0
		}
	}
}

# X68000.sdc's 2 periods to the sprite background RAM are not applied: one period is stricter (de25/NOTES.md)

# X68000.sdc: the contrast value, a slow level
set x68k_cv [x68k_keep {*|emu|X68K_top|cont|contval[*]} "contrast value"]
if {[get_collection_size $x68k_cv] > 0} { set_false_path -from $x68k_cv }

# X68000.sdc: the video address into the SDRAM caches
x68k_mc {*|emu|X68K_top|vc|vaddr*} {*|emu|X68K_top|RAM|CACHEC|*} 2 "video address to the caches"

# X68000.sdc: the YM3802's interpolator advances once in four 40 MHz clocks. Without X68000_DE25_SERIAL the board
# option is off and synthesis may remove it: no warning then.
foreach x68k_p {{*|emu|X68K_top|midi|interp_spacing[*]} {*|emu|X68K_top|midi|interp_countdown[*]}} {
	set x68k_k [get_keepers -nowarn -nocase $x68k_p]
	if {[get_collection_size $x68k_k] > 0} {
		set_multicycle_path -to $x68k_k -end -setup 4
		set_multicycle_path -to $x68k_k -end -hold 3
	}
}

# rtl/FX68K/fx68k.sdc; the instance is X68K_top's MPU
x68k_mc {*|MPU|Ir[*]} {*|MPU|microAddr[*]} 2 "fx68k Ir to microAddr"
x68k_mc {*|MPU|Ir[*]} {*|MPU|nanoAddr[*]} 2 "fx68k Ir to nanoAddr"
x68k_mc {*|MPU|nanoLatch[*]} {*|MPU|excUnit|alu|pswCcr[*]} 2 "fx68k nanoLatch to pswCcr"
x68k_mc {*|MPU|excUnit|alu|oper[*]} {*|MPU|excUnit|alu|pswCcr[*]} 2 "fx68k ALU operand to pswCcr"

# DE25 only: the PLLs' locked outputs into clk_sys, two flops each: the first samples an asynchronous signal
foreach x68k_p {{*|emu|pll_locked_s[0]} {*|emu|video_clock|lock_sync[0]}} {
	set x68k_k [x68k_keep $x68k_p "a PLL lock synchroniser"]
	if {[get_collection_size $x68k_k] > 0} { set_false_path -to $x68k_k }
}
