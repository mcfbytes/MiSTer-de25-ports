# SPDX-License-Identifier: GPL-3.0-or-later
# ToaplanV25's own constraints on the DE25-Nano, read after the shell's: ToaplanV25.sdc with this board's names and chip.
# derive_pll_clocks and derive_clock_uncertainty are the shell's. The core's logic has one clock, outclk0 (81 MHz).

# the PLL's locked output goes into a chain of three flops: the first one samples an asynchronous signal
set tp_lock [get_registers -nowarn {*|emu|power_reset[0]}]
if {[get_collection_size $tp_lock] == 0} {
	post_message -type critical_warning "ToaplanV25_DE25.sdc: no register emu|power_reset\[0\]: its false path is not applied"
} else {
	set_false_path -to $tp_lock
}

# SDRAM_CLK is outclk1 of the core's PLL (de25/core_mhz; de25/NOTES.md, "Phase")
set tp_sdck [get_clocks -nowarn {*|emu|pll|pll_inst|pll_core|de25_pll_core_outclk1}]
set tp_clk  [get_clocks -nowarn {*|emu|pll|pll_inst|pll_core|de25_pll_core_outclk0}]
if {[get_collection_size $tp_sdck] != 1 || [get_collection_size $tp_clk] != 1} {
	post_message -type critical_warning "ToaplanV25_DE25.sdc: the core PLL's clocks are not found: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $tp_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns, tOH 1.8 ns taken, inputs: setup 1.5 ns, hold 1.0 ns. Board: 0 to 0.5 ns each way, an estimate.
	set_input_delay  -clock SDRAM_CLK -max 9.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	# the controller takes a word on the second edge after the SDRAM's clock edge that puts it out
	set_multicycle_path -setup -end -from [get_clocks {SDRAM_CLK}] -to $tp_clk 2
	set tp_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 2.0  $tp_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $tp_sdout

	# the controller drives the bus three clocks longer than its WRITE, so the pads' release has a clock more of hold
	set tp_oe [get_registers -nowarn {*|emu|storage|ram|dq_oe*}]
	if {[get_collection_size $tp_oe] == 0} {
		post_message -type critical_warning "ToaplanV25_DE25.sdc: no register emu|storage|ram|dq_oe: its hold exception is not applied"
	} else {
		set_multicycle_path -hold -end -from $tp_oe -to [get_ports {SDRAM_DQ[*]}] 1
	}
}
