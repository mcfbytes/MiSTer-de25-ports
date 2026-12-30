# SPDX-License-Identifier: GPL-3.0-or-later
# Toaplan1's own constraints on the DE25-Nano, read after the shell's: Arcade-Toaplan1.sdc with this board's names.
# derive_pll_clocks and derive_clock_uncertainty are the shell's. The core's logic has one clock, outclk0 (70 MHz).

# t1_mc FROM TO: two clocks between two register patterns; a pattern that names nothing is reported
proc t1_mc {from to} {
	set f [get_keepers -nowarn $from]
	set t [get_keepers -nowarn $to]
	if {[get_collection_size $f] == 0 || [get_collection_size $t] == 0} {
		post_message -type critical_warning "Toaplan1_DE25.sdc: no keeper $from or $to: its multicycle is not applied"
		return
	}
	set_multicycle_path -start -setup -from $f -to $t 2
	set_multicycle_path -start -hold  -from $f -to $t 1
}

# fx68k microcode fetch has two cycles (ijor/fx68k fx68k.txt)
t1_mc {*|emu|*|Ir[*]} {*|emu|*|microAddr[*]}
t1_mc {*|emu|*|Ir[*]} {*|emu|*|nanoAddr[*]}
# fx68k CCR update
t1_mc {*|emu|*|nanoLatch[*]} {*|emu|*|excUnit|alu|pswCcr[*]}
t1_mc {*|emu|*|excUnit|alu|oper[*]} {*|emu|*|excUnit|alu|pswCcr[*]}

# the PLL's locked output, two flops into the core's clock: the first flop samples an asynchronous signal
set t1_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $t1_lock] == 0} {
	post_message -type critical_warning "Toaplan1_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $t1_lock
}

# SDRAM_CLK is outclk1 of the core's PLL (de25/core_mhz; de25/NOTES.md, "Phase")
set t1_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
set t1_clk  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
if {[get_collection_size $t1_sdck] != 1 || [get_collection_size $t1_clk] != 1} {
	post_message -type critical_warning "Toaplan1_DE25.sdc: the core PLL's clocks are not found: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $t1_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns, tOH 1.8 ns taken, inputs: setup 1.5 ns, hold 1.0 ns. Board: 0 to 0.5 ns each way, an estimate.
	set_input_delay  -clock SDRAM_CLK -max 9.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	# the controller takes a word on the second edge after the SDRAM's clock edge that puts it out
	set_multicycle_path -setup -end -from [get_clocks {SDRAM_CLK}] -to $t1_clk 2
	set t1_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 2.0  $t1_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $t1_sdout

	# the controller drives the word one clock longer than its WRITE, so the pads' release has a clock more of hold
	set t1_oe [get_registers -nowarn {*|emu|sdram|dq_oe*}]
	if {[get_collection_size $t1_oe] == 0} {
		post_message -type critical_warning "Toaplan1_DE25.sdc: no register emu|sdram|dq_oe: its hold exception is not applied"
	} else {
		set_multicycle_path -hold -end -from $t1_oe -to [get_ports {SDRAM_DQ[*]}] 1
	}
}
