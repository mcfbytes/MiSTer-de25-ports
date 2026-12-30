# SPDX-License-Identifier: GPL-3.0-or-later
# Psikyo's constraints on the DE25-Nano: Psikyo.sdc with instance paths for Quartus Prime Pro, read after de25.sdc. The reasons for
# each multicycle stand in Psikyo.sdc. The paths are read from the source, not from a netlist: the first build must show no critical
# warning from this file.

# ---- the SDRAM's pins. SDRAM_CLK is outclk1 of the core's PLL (de25/core_mhz; de25/NOTES.md, "Phase")
set ps_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
set ps_clk  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
if {[get_collection_size $ps_sdck] != 1 || [get_collection_size $ps_clk] != 1} {
	post_message -type critical_warning "Psikyo_DE25.sdc: the core PLL's clocks are not found: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $ps_sdck] [get_ports {SDRAM_CLK}]
	# IS42VM16320G-6 at CL2: tAC 8 ns, tOH 1.8 ns taken, inputs: setup 1.5 ns, hold 1.0 ns. Board: 0 to 0.5 ns each way, an estimate
	set_input_delay  -clock SDRAM_CLK -max 9.0 [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8 [get_ports {SDRAM_DQ[*]}]
	# the controller takes a word on the second edge after the SDRAM's clock edge that puts it out
	set_multicycle_path -setup -end -from [get_clocks {SDRAM_CLK}] -to $ps_clk 2
	set ps_out [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 2.0  $ps_out
	set_output_delay -clock SDRAM_CLK -min -1.5 $ps_out
	# the controller drives the word one clock longer than its WRITE, so the pads' release has a clock more of hold
	set ps_oe [get_registers -nowarn {*|emu|psikyo_top|u_sdram|mem_ctrl|dq_oe*}]
	if {[get_collection_size $ps_oe] == 0} {
		post_message -type critical_warning "Psikyo_DE25.sdc: no register mem_ctrl|dq_oe: its hold exception is not applied"
	} else {
		set_multicycle_path -hold -end -from $ps_oe -to [get_ports {SDRAM_DQ[*]}] 1
	}
}

# the PLL's locked output, two flops into the core's clock: the first flop samples an asynchronous signal
set ps_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $ps_lock] == 0} {
	post_message -type critical_warning "Psikyo_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $ps_lock
}

# ---- the core's multicycles
proc ps_get {pat {cmd get_registers}} {
	set c [$cmd -nowarn $pat]
	if {[get_collection_size $c] == 0} { post_message -type critical_warning "Psikyo_DE25.sdc: nothing matches $pat" }
	return $c
}
proc ps_mc {from to n} {
	if {[get_collection_size $from] > 0 && [get_collection_size $to] > 0} {
		set_multicycle_path -setup -end -from $from -to $to $n
		set_multicycle_path -hold  -end -from $from -to $to [expr {$n - 1}]
	}
}
# the 68020 kernel: a 16 MHz enable, 5 or 6 clocks apart; what follows it waits one clock for its address (acc_ph)
set ps_krn [ps_get {*|emu|psikyo_top|u_core|u_cpu|u_cpu|*}]
ps_mc $ps_krn [all_registers] 2
ps_mc $ps_krn $ps_krn 4
# the Z80: a 4 MHz enable, 21 or 22 clocks apart
set ps_t80 [ps_get {*|emu|psikyo_top|u_sound|u_cpu|*}]
ps_mc $ps_t80 [all_registers] 2
ps_mc $ps_t80 $ps_t80 4
# pixel index and colour change once in 12 clocks; only what the palettes' second read port addresses
ps_mc [ps_get {*|u_core|u_layer0|pixel_index[*] *|u_core|u_layer0|pixel_color[*] *|u_core|u_layer1|pixel_index[*] *|u_core|u_layer1|pixel_color[*]}] \
      [ps_get {*|u_core|u_palette|* *|u_core|u_palette_snap|*} get_keepers] 2
# jt12: both ends under the FM clock enable
ps_mc [ps_get {*|u_ym2610|*|u_reg|cur_ch[*] *|u_ym2610|*|u_reg|cur_op[*] *|u_ym2610|*|u_lfo|lfo_mod[*] *|u_ym2610|*|u_pg|phinc_II[*] *|u_ym2610|*|u_pg|keycode_II[*] *|u_ym2610|*|u_pg|detune_mod_II[*] *|u_ym2610|*|u_mmr|effect}] \
      [ps_get {*|u_ym2610|*|u_pg|phinc_II[*] *|u_ym2610|*|u_pg|keycode_II[*] *|u_ym2610|*|u_pg|detune_mod_II[*] *|u_ym2610|*|u_pg|u_pad|*}] 2
# OPL4: the engine runs on every other clock, but for the registers named here (opl4_pcm.sv). Upstream's two narrower multicycles of 2
# (envelope, accumulators) lie inside this one
set ps_pcm [ps_get {*|u_opl4|u_pcm|*}]
set ps_fr  [ps_get {*|u_pcm|fr_mem_valid *|u_pcm|fr_mem_data[*] *|u_pcm|tick_pending *|u_pcm|load_pending *|u_pcm|load_ch[*] *|u_pcm|mem_rd_req *|u_pcm|pcm_hdr_we *|u_pcm|key_consume *|u_pcm|ch_key[*]}]
set ps_cen [remove_from_collection $ps_pcm $ps_fr]
ps_mc $ps_cen $ps_cen 2
ps_mc [ps_get {*|u_pcm|c_rc[*] *|u_pcm|c_rr[*] *|u_pcm|c_ar[*] *|u_pcm|c_dr[*] *|u_pcm|c_sl[*] *|u_pcm|c_sr[*] *|u_pcm|c_oct[*] *|u_pcm|c_fnum[*] *|u_pcm|c_damp}] \
      [ps_get {*|u_pcm|mem_rd_req}] 2
