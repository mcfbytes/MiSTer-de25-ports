# SPDX-License-Identifier: GPL-3.0-or-later
# DEC8's own constraints on the DE25-Nano, read after the shell's: constraints/dec8_sdram.sdc with this board's chip and clock names.
# The DE10's multicycle paths (6809, 8051, sprite marks) are not here: every path keeps its one clock (de25/sdc_disposition).

# SDRAM_CLK is outclk1 of the core's PLL, 7 ns after the controller's clock (de25/core_mhz)
set d8_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
if {[get_collection_size $d8_sdck] != 1} {
	post_message -type critical_warning "DEC8_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk1: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $d8_sdck] [get_ports {SDRAM_CLK}]

	# The chip's tAC 5.5, tOH 1.8, setup 1.5 and hold 1 ns, with 0 to 0.5 ns each way for the board, an estimate (de25/NOTES.md).
	# A READ of edge 0 reaches the chip at 7 ns; its word comes 2 T + 7 + 6.5 ns after edge 0 and is taken at 3 T: no multicycle.
	set_input_delay  -clock SDRAM_CLK -max 6.5  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	# not DQML, DQMH, CKE, nCS and nCS2: constants in this controller, without a path
	set d8_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	if {[get_collection_size $d8_sdout] != 34} { post_message -type critical_warning "DEC8_DE25.sdc: not all 34 SDRAM outputs were found" }
	set_output_delay -clock SDRAM_CLK -max 2.0  $d8_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $d8_sdout
}

# the PLL's locked output and RESET, two flops each into clk_sys: the first flop samples an asynchronous signal
foreach d8_first {{*|emu|pll_lock_s[0]} {*|emu|reset_s[0]}} {
	set d8_ff [get_registers -nowarn $d8_first]
	if {[get_collection_size $d8_ff] == 0} {
		post_message -type critical_warning "DEC8_DE25.sdc: no register $d8_first: its false path is not applied"
	} else {
		set_false_path -to $d8_ff
	}
}
