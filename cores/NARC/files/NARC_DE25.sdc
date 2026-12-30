# SPDX-License-Identifier: GPL-3.0-or-later
# NARC's own constraints on the DE25-Nano, read after the shell's: the DE10's Arcade-NARC.sdc with this board's chip and
# clock names. Its clock for the two 6809s is not needed: here they run on clk_sys with enables.

# de25/core_mhz: outclk0 the SDRAM controller's 96.6 MHz, outclk1 clk_sys, outclk2 SDRAM_CLK, 5.174 ns after outclk0
set narc_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk2}]
set narc_ctl  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
if {[get_collection_size $narc_sdck] != 1 || [get_collection_size $narc_ctl] != 1} {
	post_message -type critical_warning "NARC_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk2 or 0: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $narc_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns; inputs: setup 1.5 ns, hold 1 ns. tOH is 3.8 ns, from clean runs of 96 to 101.6 MHz
	# controllers on the board: the sheet's 1.8 leaves no phase (de25/NOTES.md, "Phase")
	set_input_delay  -clock SDRAM_CLK -max 8.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 3.8  [get_ports {SDRAM_DQ[*]}]
	set narc_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nCS2 SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 1.5  $narc_sdout
	set_output_delay -clock SDRAM_CLK -min -1.0 $narc_sdout

	# a word is taken on the second controller edge after the chip's; the next word must not come before that edge
	set_multicycle_path -from [get_clocks {SDRAM_CLK}] -to $narc_ctl -setup -end 2
	set_multicycle_path -from [get_clocks {SDRAM_CLK}] -to $narc_ctl -hold -end 0
}

# the PLL's locked output, two flops into clk_sys: the first flop samples an asynchronous signal
set narc_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $narc_lock] == 0} {
	post_message -type critical_warning "NARC_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $narc_lock
}
