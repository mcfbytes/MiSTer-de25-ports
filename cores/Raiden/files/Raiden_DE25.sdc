# SPDX-License-Identifier: GPL-3.0-or-later
# Raiden's constraints on the DE25-Nano: Template.sdc with instance paths for Quartus Prime Pro, read after de25.sdc.
# The paths are read from the source, not from a netlist: the first build must show no critical warning from this file.

# SDRAM_CLK is outclk1 of the core's PLL, 9.375 ns after the controller's clock (de25/core_mhz)
set rd_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
set rd_sys  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
if {[get_collection_size $rd_sdck] != 1 || [get_collection_size $rd_sys] != 1} {
	post_message -type critical_warning "Raiden_DE25.sdc: the core PLL's clocks are not found: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $rd_sdck] [get_ports {SDRAM_CLK}]
	# IS42VM16320G-6 at CL3: tAC 5.5 ns, tOH 2.5 ns, setup 1.5, hold 1; 0 to 0.5 ns of trace each way is an estimate
	set_input_delay  -clock SDRAM_CLK -max 6.5 [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 2.5 [get_ports {SDRAM_DQ[*]}]
	set rd_out [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 2.0  $rd_out
	set_output_delay -clock SDRAM_CLK -min -1.5 $rd_out
	# the controller drives the word one clock longer than its WRITE, so the pads' release has a clock more of hold
	set rd_oe [get_registers -nowarn {*|emu|sdram_ctrl|sdram_dq_oe*}]
	if {[get_collection_size $rd_oe] == 0} {
		post_message -type critical_warning "Raiden_DE25.sdc: no register emu|sdram_ctrl|sdram_dq_oe: its hold exception is not applied"
	} else {
		set_multicycle_path -hold -end -from $rd_oe -to [get_ports {SDRAM_DQ[*]}] 1
	}
	# the word of chip edge 6T+9.375 is taken at 8T: the second controller edge after it
	set_multicycle_path -setup -end -from [get_clocks {SDRAM_CLK}] -to $rd_sys 2
}

# name -> pattern; an empty one is a critical warning, not a silent loss
proc rd_get {pat {cmd get_registers}} {
	set c [$cmd -nowarn $pat]
	if {[get_collection_size $c] == 0} {
		post_message -type critical_warning "Raiden_DE25.sdc: nothing matches $pat"
	}
	return $c
}
proc rd_mc {from to n} {
	if {[get_collection_size $from] > 0 && [get_collection_size $to] > 0} {
		set_multicycle_path -setup -from $from -to $to $n
		set_multicycle_path -hold  -from $from -to $to [expr {$n - 1}]
	}
}

# audio: CE-gated, 24 clocks between active edges (Template.sdc)
set rd_audio [rd_get {*|u_audio|*}]
rd_mc $rd_audio $rd_audio 24

# video: vpos moves once a line, hpos once a pixel (16 clocks)
set rd_vpos [rd_get {*|u_video_timing|vpos[*]}]
rd_mc $rd_vpos [rd_get {*|u_bg|tile_col_pf* *|u_fg|tile_col_pf*}] 4
set rd_hpos [rd_get {*|u_video_timing|hpos[*]}]
rd_mc $rd_hpos [rd_get {*|u_vbus|pal_*}] 4
set rd_palb [rd_get {*|emu|pal_b_addr[*]}]
rd_mc $rd_hpos $rd_palb 4
rd_mc [rd_get {*|u_main|ctrl_reg[6]*}] $rd_palb 4

# V30 microcoded core, CE every 8 clocks; t1_half2 (negative edge) stays single cycle
set rd_v30 [add_to_collection [rd_get {*|u_eu|*} get_keepers] [rd_get {*|u_biu|*} get_keepers]]
set rd_bus [rd_get {*|u_cpu|u_core|addr_lat[*] *|u_cpu|u_core|be_lat[*] *|u_cpu|u_core|dout_lat[*] *|u_cpu|u_core|t_state[*] *|u_cpu|u_core|lat_type[*] *|u_cpu|u_core|is_read_cycle *|u_cpu|u_core|is_write_cycle *|u_cpu|u_core|addr_valid *|u_cpu|u_core|a0_lat *|u_cpu|u_core|inta_prev *|u_cpu|u_core|inta_second} get_keepers]
set rd_v30 [add_to_collection $rd_v30 $rd_bus]
set rd_half [get_keepers -nowarn {*|u_biu|t1_half2*}]
if {[get_collection_size $rd_half] > 0} { set rd_v30 [remove_from_collection $rd_v30 $rd_half] }
rd_mc $rd_v30 $rd_v30 4
rd_mc $rd_v30 [rd_get {*|u_cpu|u_core|ad_q[*] *|u_cpu|u_core|bs_q[*] *|u_cpu|u_core|ube_n_q}] 4

# savestate restore: address, data and WE are held before the capture that counts (rtl/Raiden/v30_new/v30_bus.sv)
rd_mc [rd_get {*|u_core|ss_addr_q[*]}] $rd_v30 4
set rd_we [rd_get {*|u_core|ss_we_q}]
rd_mc $rd_we $rd_v30 4
rd_mc [rd_get {*|u_core|ss_wdata_q[*]}] $rd_v30 3

# OSD volume selectors are quasi-static
set rd_status [rd_get {*|hps_io|status[*]}]
if {[get_collection_size $rd_status] > 0 && [get_collection_size $rd_audio] > 0} {
	set_false_path -from $rd_status -to $rd_audio
}

rd_mc [rd_get {*irq_pending_ce*}] $rd_v30 4

# output filter: CE every 5 or 6 clocks; `out` runs on another enable and stays single cycle
set rd_lpf [rd_get {*|u_audio_lpf|*}]
set rd_lpf_out [get_registers -nowarn {*|u_audio_lpf|out[*]}]
if {[get_collection_size $rd_lpf_out] > 0} { set rd_lpf [remove_from_collection $rd_lpf $rd_lpf_out] }
rd_mc $rd_lpf $rd_lpf 4

# the PLL's locked output, two flops into the core's clock: the first flop samples an asynchronous signal
set rd_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $rd_lock] == 0} {
	post_message -type critical_warning "Raiden_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $rd_lock
}
