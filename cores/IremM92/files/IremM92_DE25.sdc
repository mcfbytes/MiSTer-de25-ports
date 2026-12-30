# SPDX-License-Identifier: GPL-3.0-or-later
# IremM92's own constraints on the DE25-Nano, read after the shell's: the SDRAM pins (de25/NOTES.md, "Phase").

# SDRAM_CLK is outclk2 of the core's PLL (de25/core_mhz)
set m92_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk2}]
set m92_clk  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
if {[get_collection_size $m92_sdck] != 1 || [get_collection_size $m92_clk] != 1} {
	post_message -type critical_warning "IremM92_DE25.sdc: the core PLL's clocks are not found: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $m92_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL3: tAC 5.5 ns, tOH 2.5 ns, inputs: setup 1.5 ns, hold 1.0 ns. Board: 0 to 0.5 ns each way, an estimate.
	set_input_delay  -clock SDRAM_CLK -max 6.5  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 2.5  [get_ports {SDRAM_DQ[*]}]
	# the controller takes a word on the second edge after the SDRAM's clock edge that puts it out
	set_multicycle_path -setup -end -from [get_clocks {SDRAM_CLK}] -to $m92_clk 2
	set m92_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 2.0  $m92_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $m92_sdout

	# the controller drives the word one clock longer than its WRITE, so the pads' release has a clock more of hold
	set m92_oe [get_registers -nowarn {*|emu|sdram|dq_oe*}]
	if {[get_collection_size $m92_oe] == 0} {
		post_message -type critical_warning "IremM92_DE25.sdc: no register emu|sdram|dq_oe: its hold exception is not applied"
	} else {
		set_multicycle_path -hold -end -from $m92_oe -to [get_ports {SDRAM_DQ[*]}] 1
	}
}

# the PLL's locked output, two flops into clk_ram: the first flop samples an asynchronous signal
set m92_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $m92_lock] == 0} {
	post_message -type critical_warning "IremM92_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $m92_lock
}
