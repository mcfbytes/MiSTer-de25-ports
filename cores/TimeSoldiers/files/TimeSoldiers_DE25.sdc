# SPDX-License-Identifier: GPL-3.0-or-later
# TimeSoldiers's own constraints on the DE25-Nano, read after the shell's: alpha68k.sdc and rtl/fx68k/fx68k.sdc
# as far as this board has their subject (de25/sdc_disposition), with its chip and clock names.

# SDRAM_CLK is outclk1 of the core's PLL, 6 ns after the controller's clock; outclk2, 7 ns after it, samples the data (de25/core_mhz)
set ts_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
set ts_dqin [get_registers -nowarn {*|emu|sdram|dq_in[*]}]
if {[get_collection_size $ts_sdck] != 1 || [get_collection_size $ts_dqin] < 16} {
	post_message -type critical_warning "TimeSoldiers_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk1 or no registers emu|sdram|dq_in: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $ts_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns, tOH 1.8 ns (no load); inputs: setup 1.5 ns, hold 1 ns.
	# The board: 0 to 0.5 ns for the clock's way and the same for a data or command line, an estimate (de25/NOTES.md, "SDRAM")
	set_input_delay  -clock SDRAM_CLK -max 9.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	set ts_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nCS2 SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	if {[get_collection_size $ts_sdout] != 38} { post_message -type critical_warning "TimeSoldiers_DE25.sdc: not all 38 SDRAM outputs were found" }
	set_output_delay -clock SDRAM_CLK -max 2.0  $ts_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $ts_sdout

	# A word leaves the chip after a clock edge at 6 ns and is taken 14.9 ns later: the second edge of outclk2, not the one 1 ns later.
	# That earlier edge is the one the word must not reach yet: hold 0.
	set_multicycle_path -setup -end 2 -from [get_ports {SDRAM_DQ[*]}] -to $ts_dqin
	set_multicycle_path -hold  -end 0 -from [get_ports {SDRAM_DQ[*]}] -to $ts_dqin
}

# ts_cut WHAT OBJECTS: an asynchronous signal into the first flop of a synchroniser
proc ts_cut {what to} {
	if {[get_collection_size $to] == 0} {
		post_message -type critical_warning "TimeSoldiers_DE25.sdc: no $what: its false path is not applied"
	} else {
		set_false_path -to $to
	}
}
ts_cut {register emu|pll_lock_s[0]} [get_registers -nowarn {*|emu|pll_lock_s[0]}]
# the CPU's reset: asserted at once, released on two enables
ts_cut {pin emu|cpu_reset_*|clrn} [get_pins -nowarn -compatibility_mode {*|emu|cpu_reset_meta|clrn *|emu|cpu_reset_sync|clrn}]

# ts_mc FROM TO: rtl/fx68k/fx68k.sdc's two clocks between registers whose enables are at least three clocks apart (18 or 20 MHz)
proc ts_mc {from to} {
	set f [get_keepers -nowarn $from]
	set t [get_keepers -nowarn $to]
	if {[get_collection_size $f] == 0 || [get_collection_size $t] == 0} {
		post_message -type critical_warning "TimeSoldiers_DE25.sdc: no $from or no $to: its multicycle is not applied"
		return
	}
	set_multicycle_path -start -setup -from $f -to $t 2
	set_multicycle_path -start -hold  -from $f -to $t 1
}
ts_mc {*|emu|fx68k|Ir[*]} {*|emu|fx68k|microAddr[*]}
ts_mc {*|emu|fx68k|Ir[*]} {*|emu|fx68k|nanoAddr[*]}
ts_mc {*|emu|fx68k|nanoLatch[*]} {*|emu|fx68k|excUnit|alu|pswCcr[*]}
ts_mc {*|emu|fx68k|excUnit|alu|oper[*]} {*|emu|fx68k|excUnit|alu|pswCcr[*]}
