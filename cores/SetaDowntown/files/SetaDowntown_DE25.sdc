# SPDX-License-Identifier: GPL-3.0-or-later
# SetaDowntown's own constraints on the DE25-Nano, read after the shell's: SetaDowntown.sdc with this board's chip and clock names.

# de25/core_mhz: outclk0 the core's and the SDRAM controller's 96 MHz, outclk1 SDRAM_CLK, 5.208 ns after it, outclk2 the picture's 48 MHz
set sd_ctl  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
set sd_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
if {[get_collection_size $sd_sdck] != 1 || [get_collection_size $sd_ctl] != 1} {
	post_message -type critical_warning "SetaDowntown_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk0 or 1: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $sd_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns; inputs: setup 1.5 ns, hold 1 ns. tOH is 3.8 ns, from clean runs of 96 to 101.6 MHz
	# controllers on the board: the sheet's 1.8 leaves no phase (de25/NOTES.md, "SDRAM")
	set_input_delay  -clock SDRAM_CLK -max 8.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 3.8  [get_ports {SDRAM_DQ[*]}]
	# not CKE, nCS and nCS2: constants in this controller, without a path
	set sd_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	if {[get_collection_size $sd_sdout] != 36} { post_message -type critical_warning "SetaDowntown_DE25.sdc: not all 36 SDRAM outputs were found" }
	set_output_delay -clock SDRAM_CLK -max 1.5  $sd_sdout
	set_output_delay -clock SDRAM_CLK -min -1.0 $sd_sdout

	# a word is taken on the second controller edge after the chip's; the next word must not come before that edge
	set_multicycle_path -from [get_clocks {SDRAM_CLK}] -to $sd_ctl -setup -end 2
	set_multicycle_path -from [get_clocks {SDRAM_CLK}] -to $sd_ctl -hold -end 0
}

# fx68k: its enables are three clocks apart or more (rtl/cpu/maincpu.sv, cpu_half); SetaDowntown.sdc has the audit
set sd_68k [get_registers -nowarn {*|emu|seta_core|u_cpu|u_cpu|*}]
if {[get_collection_size $sd_68k] == 0} {
	post_message -type critical_warning "SetaDowntown_DE25.sdc: no register emu|seta_core|u_cpu|u_cpu: the CPU's multicycle is not applied"
} else {
	set_multicycle_path -setup -from $sd_68k -to $sd_68k 3
	set_multicycle_path -hold  -from $sd_68k -to $sd_68k 2
}

# the game's number: written by the MRA before the core starts, then constant
set sd_mod [get_registers -nowarn {*|emu|mod_byte[*]}]
if {[get_collection_size $sd_mod] == 0} {
	post_message -type critical_warning "SetaDowntown_DE25.sdc: no register emu|mod_byte: its false path is not applied"
} else {
	set_false_path -from $sd_mod
}

# jt03 (tndrcade): the phase generator's two clocks between registers that move with its clock enable, one clock in 48 or more
set sd_js [get_registers -nowarn {*|u_ym0|*|u_reg|cur_ch[*] *|u_ym0|*|u_reg|cur_op[*] *|u_ym0|*|lfo_mod[*] *|u_ym0|*|u_pg|phinc_II[*] *|u_ym0|*|u_pg|keycode_II[*] *|u_ym0|*|u_pg|detune_mod_II[*] *|u_ym0|*|u_mmr|effect}]
set sd_jd [get_registers -nowarn {*|u_ym0|*|u_pg|phinc_II[*] *|u_ym0|*|u_pg|keycode_II[*] *|u_ym0|*|u_pg|detune_mod_II[*] *|u_ym0|*|u_pg|u_pad|* *|u_ym0|*|u_pg|u_phsh|*}]
if {[get_collection_size $sd_js] == 0 || [get_collection_size $sd_jd] == 0} {
	post_message -type critical_warning "SetaDowntown_DE25.sdc: no jt03 registers: the phase generator's multicycle is not applied"
} else {
	set_multicycle_path -setup -end 2 -from $sd_js -to $sd_jd
	set_multicycle_path -hold  -end 1 -from $sd_js -to $sd_jd
}

# the PLL's locked output and RESET, two flops each into clk_sys: the first flop samples an asynchronous signal
foreach sd_first {{*|emu|pll_lock_s[0]} {*|emu|reset_s[0]}} {
	set sd_ff [get_registers -nowarn $sd_first]
	if {[get_collection_size $sd_ff] == 0} {
		post_message -type critical_warning "SetaDowntown_DE25.sdc: no register $sd_first: its false path is not applied"
	} else {
		set_false_path -to $sd_ff
	}
}
