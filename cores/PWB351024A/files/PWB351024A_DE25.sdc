# SPDX-License-Identifier: GPL-3.0-or-later
# PWB351024A's own constraints on the DE25-Nano, read after the shell's: the DE10's PWB351024A.sdc with this board's chip and clock names.

# SDRAM_CLK is outclk1 of the core's PLL, 5.555 ns after the controller's clock (de25/core_mhz)
set pwb_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
if {[get_collection_size $pwb_sdck] != 1} {
	post_message -type critical_warning "PWB351024A_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk1: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $pwb_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns, tOH 1.8 ns (no load); inputs: setup 1.5 ns, hold 1 ns.
	# The board: 0 to 0.5 ns for the clock's way and the same for a data or command line, an estimate (de25/NOTES.md, "SDRAM")
	set_input_delay  -clock SDRAM_CLK -max 9.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	set pwb_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nCS2 SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	if {[get_collection_size $pwb_sdout] != 38} { post_message -type critical_warning "PWB351024A_DE25.sdc: not all 38 SDRAM outputs were found" }
	set_output_delay -clock SDRAM_CLK -max 2.0  $pwb_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $pwb_sdout
}

# the PLL's locked output and RESET, two flops into clk_sys: the first flop samples an asynchronous signal
set pwb_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $pwb_lock] == 0} {
	post_message -type critical_warning "PWB351024A_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $pwb_lock
}

# The K051733's division and square root, from the operands (bytes 0 to 5) to the register that keeps the result: the DE10's 4 clocks.
# An operand is written and a result taken on the 6809's Q, 8 clocks apart and more (rtl/framework/platform/pwb_math_timing.sdc)
set pwb_math_dst [get_registers -nowarn {*|u_bus|math_read_data[*]}]
set pwb_math_src [get_registers -nowarn {*|u_bus|math|ram[0][*] *|u_bus|math|ram[1][*] *|u_bus|math|ram[2][*] *|u_bus|math|ram[3][*] *|u_bus|math|ram[4][*] *|u_bus|math|ram[5][*]}]
if {[get_collection_size $pwb_math_dst] < 8 || [get_collection_size $pwb_math_src] < 48} {
	post_message -type critical_warning "PWB351024A_DE25.sdc: [get_collection_size $pwb_math_src] operand and [get_collection_size $pwb_math_dst] result registers of the K051733 found, not 48 and 8: those not found keep one clock"
}
if {[get_collection_size $pwb_math_dst] > 0 && [get_collection_size $pwb_math_src] > 0} {
	set_multicycle_path -setup 4 -from $pwb_math_src -to $pwb_math_dst
	set_multicycle_path -hold 3 -from $pwb_math_src -to $pwb_math_dst
}
