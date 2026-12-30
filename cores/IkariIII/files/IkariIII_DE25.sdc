# SPDX-License-Identifier: GPL-3.0-or-later
# IkariIII's own constraints on the DE25-Nano, read after the shell's: snk68.sdc, snk68_cdc.sdc, snk68_sdram.sdc and rtl/fx86k/fx68k.sdc
# as far as this board has their subject (de25/sdc_disposition), with its chip and clock names.

# SDRAM_CLK is outclk1 of the core's PLL, 6 ns after the controller's clock; outclk2, 7 ns after it, samples the data (de25/core_mhz)
set ik_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
set ik_dqin [get_registers -nowarn {*|emu|sdram|dq_in[*]}]
if {[get_collection_size $ik_sdck] != 1 || [get_collection_size $ik_dqin] < 16} {
	post_message -type critical_warning "IkariIII_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk1 or no registers emu|sdram|dq_in: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $ik_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns, tOH 1.8 ns (no load); inputs: setup 1.5 ns, hold 1 ns.
	# The board: 0 to 0.5 ns for the clock's way and the same for a data or command line, an estimate (de25/NOTES.md, "SDRAM")
	set_input_delay  -clock SDRAM_CLK -max 9.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	set ik_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nCS2 SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	if {[get_collection_size $ik_sdout] != 38} { post_message -type critical_warning "IkariIII_DE25.sdc: not all 38 SDRAM outputs were found" }
	set_output_delay -clock SDRAM_CLK -max 2.0  $ik_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $ik_sdout

	# A word leaves the chip after a clock edge at 6 ns and is taken 14.9 ns later: the second edge of outclk2, not the one 1 ns later.
	# That earlier edge is the one the word must not reach yet: hold 0.
	set_multicycle_path -setup -end 2 -from [get_ports {SDRAM_DQ[*]}] -to $ik_dqin
	set_multicycle_path -hold  -end 0 -from [get_ports {SDRAM_DQ[*]}] -to $ik_dqin
}

# ik_cut WHAT OBJECTS: an asynchronous signal into the first flop of a synchroniser
proc ik_cut {what to} {
	if {[get_collection_size $to] == 0} {
		post_message -type critical_warning "IkariIII_DE25.sdc: no $what: its false path is not applied"
	} else {
		set_false_path -to $to
	}
}
ik_cut {register emu|pll_lock_s[0]} [get_registers -nowarn {*|emu|pll_lock_s[0]}]
# the reset synchronisers: asserted at once, released on their own clock
ik_cut {pin emu|*reset*|release_pipe[*]|clrn} [get_pins -nowarn -compatibility_mode {*|emu|*|release_pipe[*]|clrn}]

# ik_mc FROM TO: rtl/fx86k/fx68k.sdc's two clocks between registers whose enables are at least four clocks apart here
proc ik_mc {from to} {
	set f [get_keepers -nowarn $from]
	set t [get_keepers -nowarn $to]
	if {[get_collection_size $f] == 0 || [get_collection_size $t] == 0} {
		post_message -type critical_warning "IkariIII_DE25.sdc: no $from or no $to: its multicycle is not applied"
		return
	}
	set_multicycle_path -start -setup -from $f -to $t 2
	set_multicycle_path -start -hold  -from $f -to $t 1
}
ik_mc {*|emu|fx68k|Ir[*]} {*|emu|fx68k|microAddr[*]}
ik_mc {*|emu|fx68k|Ir[*]} {*|emu|fx68k|nanoAddr[*]}
ik_mc {*|emu|fx68k|nanoLatch[*]} {*|emu|fx68k|excUnit|alu|pswCcr[*]}
ik_mc {*|emu|fx68k|excUnit|alu|oper[*]} {*|emu|fx68k|excUnit|alu|pswCcr[*]}
