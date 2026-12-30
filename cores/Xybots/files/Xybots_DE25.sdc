# SPDX-License-Identifier: GPL-3.0-or-later
# Xybots's own constraints on the DE25-Nano, read after the shell's: the DE10's Xybots.sdc with this board's chip and clock names.

# SDRAM_CLK is outclk1 of the core's PLL, 8.73 ns after the controller's clock (de25/core_mhz)
set xy_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
if {[get_collection_size $xy_sdck] != 1} {
	post_message -type critical_warning "Xybots_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk1: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $xy_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns, tOH 1.8 ns (no load); inputs: setup 1.5 ns, hold 1 ns.
	# The board: 0 to 0.5 ns for the clock's way and the same for a data or command line, an estimate (de25/NOTES.md, "SDRAM")
	set_input_delay  -clock SDRAM_CLK -max 9.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	set xy_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 2.0  $xy_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $xy_sdout
}

# the PLL's locked output and RESET, two flops each into clk_sys: the first flop samples an asynchronous signal
foreach r {{*|emu|pll_lock_s[0]} {*|emu|reset_s[0]}} {
	set xy_first [get_registers -nowarn $r]
	if {[get_collection_size $xy_first] == 0} {
		post_message -type critical_warning "Xybots_DE25.sdc: no register $r: its false path is not applied"
	} else {
		set_false_path -to $xy_first
	}
}

# FROM TO SETUP: a multicycle between registers with one clock enable, only where both exist; the reasons are in Xybots.sdc
proc xy_multi {from to n} {
	set f [get_registers -nowarn $from]
	set t [get_registers -nowarn $to]
	if {[get_collection_size $f] == 0 || [get_collection_size $t] == 0} {
		post_message -type warning "Xybots_DE25.sdc: no registers for the multicycle from $from to $to: timed at one clock"
	} else {
		set_multicycle_path -setup -end $n -from $f -to $t
		set_multicycle_path -hold -end [expr {$n - 1}] -from $f -to $t
	}
}
# fx68k's opcode decoder: Ir and both addresses load every 16th clock at the earliest
xy_multi {*|u_main|u_cpu|u_fx68k|Ir[*]} {*|u_main|u_cpu|u_fx68k|microAddr[*]} 2
xy_multi {*|u_main|u_cpu|u_fx68k|Ir[*]} {*|u_main|u_cpu|u_fx68k|nanoAddr[*]} 2
# jt51: the LFO and the channel and operator registers into the phase generator, every 32nd clock
xy_multi {*|u_jsa|u_ym|u_jt51|u_lfo|pm[*]} {*|u_jsa|u_ym|u_jt51|u_pg|keycode_II[*]} 2
xy_multi {*|u_jsa|u_ym|u_jt51|u_mmr|u_reg|u_csr_ch|kc[*]*} {*|u_jsa|u_ym|u_jt51|u_pg|keycode_II[*]} 2
xy_multi {*|u_jsa|u_ym|u_jt51|u_mmr|u_reg|u_csr_ch|kf[*]*} {*|u_jsa|u_ym|u_jt51|u_pg|keycode_II[*]} 2
xy_multi {*|u_jsa|u_ym|u_jt51|u_mmr|u_reg|u_csr_ch|pms[*]*} {*|u_jsa|u_ym|u_jt51|u_pg|keycode_II[*]} 2
xy_multi {*|u_jsa|u_ym|u_jt51|u_mmr|u_reg|u_csr_op|u_reg1op|*} {*|u_jsa|u_ym|u_jt51|u_pg|keycode_II[*]} 2
# the 6502's registers, all but its reset's: one enable, every 32nd clock
set xy_t65 [get_registers -nowarn {*|u_jsa|u_cpu|u_t65|*}]
set xy_t65r [get_registers -nowarn {*|u_jsa|u_cpu|u_t65|Res_n_i *|u_jsa|u_cpu|u_t65|Res_n_d}]
if {[get_collection_size $xy_t65] == 0} {
	post_message -type warning "Xybots_DE25.sdc: no registers of the 6502: timed at one clock"
} else {
	set xy_t65 [remove_from_collection $xy_t65 $xy_t65r]
	set_multicycle_path -setup -end 8 -from $xy_t65 -to $xy_t65
	set_multicycle_path -hold -end 7 -from $xy_t65 -to $xy_t65
}
