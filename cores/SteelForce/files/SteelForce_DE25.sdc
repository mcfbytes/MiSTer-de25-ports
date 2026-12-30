# SPDX-License-Identifier: GPL-3.0-or-later
# SteelForce's own constraints on the DE25-Nano, read after the shell's: the DE10's SteelForce.sdc with this board's chip and clock names.

# SDRAM_CLK is outclk1 of the core's PLL, 6 ns after the controller's clock (de25/core_mhz)
set sf_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
if {[get_collection_size $sf_sdck] != 1} {
	post_message -type critical_warning "SteelForce_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk1: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $sf_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns, tOH 1.8 ns (no load); inputs: setup 1.5 ns, hold 1 ns.
	# The board: 0 to 0.5 ns for the clock's way and the same for a data or command line, an estimate (de25/NOTES.md, "Phase").
	# READ leaves on edge 0, the chip takes it at 6 ns, its word comes after T + 6 + 9 ns and is taken at 2 T: no multicycle.
	set_input_delay  -clock SDRAM_CLK -max 9.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	set sf_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 2.0  $sf_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $sf_sdout
}

# the PLL's locked output, two flops into clk_sys: the first flop samples an asynchronous signal
set sf_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $sf_lock] == 0} {
	post_message -type critical_warning "SteelForce_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $sf_lock
}
