# SPDX-License-Identifier: GPL-3.0-or-later
# Air Buster's own constraints on the DE25-Nano, read after the shell's: the DE10's AirBuster.sdc with this board's chip and clock names.

# SDRAM_CLK is outclk1 of the core's PLL, 7 ns after the controller's clock (de25/core_mhz)
set ab_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
if {[get_collection_size $ab_sdck] != 1} {
	post_message -type critical_warning "AirBuster_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk1: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $ab_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL3: tAC 5.5 ns, tOH 1.8 ns (no load); inputs: setup 1.5 ns, hold 1 ns.
	# The board: 0 to 0.5 ns for the clock's way and the same for a data or command line, an estimate (de25/NOTES.md, "Phase").
	# READ leaves on edge 0, the chip takes it at 7 ns, its word comes after 2 T + 7 + 6.5 ns and is taken at 3 T: no multicycle.
	set_input_delay  -clock SDRAM_CLK -max 6.5  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	set ab_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nCS2 SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	if {[get_collection_size $ab_sdout] != 38} { post_message -type critical_warning "AirBuster_DE25.sdc: not all 38 SDRAM outputs were found" }
	set_output_delay -clock SDRAM_CLK -max 2.0  $ab_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $ab_sdout
}

# the PLL's locked output and RESET, two flops into clk_sys: the first flop samples an asynchronous signal
set ab_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $ab_lock] == 0} {
	post_message -type critical_warning "AirBuster_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $ab_lock
}
