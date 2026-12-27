# SPDX-License-Identifier: GPL-3.0-or-later
# The ZX Spectrum Next core's constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip). The core runs on
# de25_pll_core's outclk0 (28 MHz), outclk1 (56) and outclk2 (112), all edge-aligned; outclk3 is SDRAM_CLK only. It makes no
# clock of its own: the CPU, 14 and 7 MHz clocks are enables. Reasons and what to read first: de25/NOTES.md, "Timing constraints".

# the PLL's locked output and RESET are asynchronous: the first of two flops samples each
foreach zxn_p {{*|emu|rst_s[0]} {*|emu|sdram|init_s[0]}} {
	set zxn_r [get_registers -nowarn $zxn_p]
	if {[get_collection_size $zxn_r] > 0} {
		set_false_path -to $zxn_r
	} else {
		post_message -type critical_warning "ZXNext_DE25.sdc: no register $zxn_p: its constraint is not applied"
	}
}

# Every register of the Z80N (de25/rtl/t80n_a5.vhd) takes the one enable ce_cpu_r, never set in two clocks running:
# its paths to itself have two clocks of 56 MHz. zxn_vhdl.py counts the edges, zxn_cpuclk_model.py walks the enable.
set zxn_z80 [get_registers -nowarn {*|emu|zxnext_top|zxnext|cpu_mod|z80n|*}]
if {[get_collection_size $zxn_z80] > 0} {
	set_multicycle_path -from $zxn_z80 -to $zxn_z80 -setup 2
	set_multicycle_path -from $zxn_z80 -to $zxn_z80 -hold 1
} else {
	post_message -type critical_warning "ZXNext_DE25.sdc: no Z80N registers found: their two clocks are not applied"
}

# Off until a first timing report shows the names match and the paths need it: 1 turns them on.
#   a. the Z80N changes and samples on rising edges of the 28 MHz clock only, so to and from that clock's rising edge it has two clocks
#   b. contention is read once in 8 clocks, at 3.5 MHz only, and nothing feeding it from a rising edge moves in the last two
# Never between ce_cpu_r's registers and ce_cpu_f's, nor to or from a falling edge of 28 MHz: those have one clock.
set zxn_more 0
if {$zxn_more} {
	set zxn_c28 [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
	set zxn_c56 [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
	set zxn_con [get_nets -nowarn {*|emu|zxnext_top|zxn_clock_contend}]
	if {[get_collection_size $zxn_c28] != 1 || [get_collection_size $zxn_c56] != 1 || [get_collection_size $zxn_con] != 1} {
		post_message -type critical_warning "ZXNext_DE25.sdc: a clock or the contention net was not found: the extra exceptions are not applied"
	} else {
		set_multicycle_path -rise_from $zxn_c28 -to $zxn_z80 -end -setup 2
		set_multicycle_path -rise_from $zxn_c28 -to $zxn_z80 -end -hold 1
		set_multicycle_path -from $zxn_z80 -rise_to $zxn_c28 -start -setup 2
		set_multicycle_path -from $zxn_z80 -rise_to $zxn_c28 -start -hold 1
		foreach zxn_c [list $zxn_c28 $zxn_c56] {
			set_multicycle_path -rise_from $zxn_c -through $zxn_con -rise_to $zxn_c56 -end -setup 2
			set_multicycle_path -rise_from $zxn_c -through $zxn_con -rise_to $zxn_c56 -end -hold 1
		}
	}
}
