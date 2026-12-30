# SPDX-License-Identifier: GPL-3.0-or-later
# Seta's own constraints on the DE25-Nano, read after the shell's: Seta.sdc with this board's chip and clock names.

# de25/core_mhz: outclk0 the core's and the SDRAM controller's 96 MHz, outclk1 SDRAM_CLK, 5.208 ns after it, outclk2 the picture's 48 MHz
set st_ctl  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
set st_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
if {[get_collection_size $st_sdck] != 1 || [get_collection_size $st_ctl] != 1} {
	post_message -type critical_warning "Seta_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk0 or 1: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $st_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns; inputs: setup 1.5 ns, hold 1 ns. tOH is 3.8 ns, from clean runs of 96 to 101.6 MHz
	# controllers on the board: the sheet's 1.8 leaves no phase (de25/NOTES.md, "SDRAM")
	set_input_delay  -clock SDRAM_CLK -max 8.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 3.8  [get_ports {SDRAM_DQ[*]}]
	# not CKE, nCS and nCS2: constants in this controller, without a path
	set st_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	if {[get_collection_size $st_sdout] != 36} { post_message -type critical_warning "Seta_DE25.sdc: not all 36 SDRAM outputs were found" }
	set_output_delay -clock SDRAM_CLK -max 1.5  $st_sdout
	set_output_delay -clock SDRAM_CLK -min -1.0 $st_sdout

	# a word is taken on the second controller edge after the chip's; the next word must not come before that edge
	set_multicycle_path -from [get_clocks {SDRAM_CLK}] -to $st_ctl -setup -end 2
	set_multicycle_path -from [get_clocks {SDRAM_CLK}] -to $st_ctl -hold -end 0
}

# fx68k: its enables are three clocks apart or more (rtl/cpu/maincpu.sv, cpu_half); Seta.sdc has the audit
set st_68k [get_registers -nowarn {*|emu|seta_core|u_cpu|u_cpu|*}]
if {[get_collection_size $st_68k] == 0} {
	post_message -type critical_warning "Seta_DE25.sdc: no register emu|seta_core|u_cpu|u_cpu: the CPU's multicycle is not applied"
} else {
	set_multicycle_path -setup -from $st_68k -to $st_68k 3
	set_multicycle_path -hold  -from $st_68k -to $st_68k 2
}

# the game's number: written by the MRA before the core starts, then constant
set st_mod [get_registers -nowarn {*|emu|mod_byte[*]}]
if {[get_collection_size $st_mod] == 0} {
	post_message -type critical_warning "Seta_DE25.sdc: no register emu|mod_byte: its false path is not applied"
} else {
	set_false_path -from $st_mod
}

# the PLL's locked output and RESET, two flops each into clk_sys: the first flop samples an asynchronous signal
foreach st_first {{*|emu|pll_lock_s[0]} {*|emu|reset_s[0]}} {
	set st_ff [get_registers -nowarn $st_first]
	if {[get_collection_size $st_ff] == 0} {
		post_message -type critical_warning "Seta_DE25.sdc: no register $st_first: its false path is not applied"
	} else {
		set_false_path -to $st_ff
	}
}
