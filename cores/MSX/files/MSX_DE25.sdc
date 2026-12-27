# SPDX-License-Identifier: GPL-3.0-or-later
# The MSX core's own constraints on the DE25-Nano: MSX.sdc with the IOPLL's clock names, read after the shell's.
# Left out: the false paths of USER_IO, SD_SPI_* and ADC_* (the pins are not on this board or not wired yet).

proc msx_clk {n what} {
	set c [get_clocks -nowarn "*|emu|pll|pll_core|de25_pll_core_outclk$n"]
	if {[get_collection_size $c] == 0} {
		post_message -type critical_warning "MSX_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk$n ($what)"
	}
	return $c
}
proc msx_regs {pat what} {
	set r [get_registers -nowarn $pat]
	if {[get_collection_size $r] == 0} {
		post_message -type critical_warning "MSX_DE25.sdc: no register $pat ($what): its constraint is not applied"
	}
	return $r
}

set msx_sdram [msx_clk 0 clk_sdram]
set msx_core  [msx_clk 1 clk_core]

# The CPU's SDRAM request (address decode, clk_core combinational logic) is sampled by sdram.sv only on the 2nd clk_sdram
# edge after a clk_core edge (ch1_sample); so are cpu_phase_next and ch1_free (ch1_ph_free, ch1_lat_free).
set msx_ch1 [msx_regs {*|emu|sdram|ch1_*} "ch1 request"]
if {[get_collection_size $msx_ch1] > 0 && [get_collection_size $msx_core] > 0} {
	set_multicycle_path -setup -end 2 -from $msx_core -to $msx_ch1
	set_multicycle_path -hold  -end 1 -from $msx_core -to $msx_ch1
}

# CPU read data: ch1_saved_data is loaded one clk_sdram after an edge both clocks share (dq_in has the pins' data on that
# edge) and the CPU takes it on the next clk_core edge: 3 clk_sdram (the DE10, without dq_in, has 4).
set msx_dat [msx_regs {*|emu|sdram|ch1_saved_data[*]} "ch1 read data"]
if {[get_collection_size $msx_dat] > 0 && [get_collection_size $msx_core] > 0} {
	set_multicycle_path -setup -start 3 -from $msx_dat -to $msx_core
	set_multicycle_path -hold  -start 2 -from $msx_dat -to $msx_core
}

# reset_sync's asynchronous side: the PLL's locked and the shell's RESET, released through two flops of the own clock
set msx_arst [get_pins -nowarn -compatibility_mode {*|emu|rst_sync_*|sync[*]|clrn}]
if {[get_collection_size $msx_arst] > 0} {
	set_false_path -to $msx_arst
} else {
	post_message -type critical_warning "MSX_DE25.sdc: no pin *|emu|rst_sync_*|sync\[*\]|clrn: the asynchronous resets are timed as data"
}

# The SDRAM pins carry no constraint: their registers are in the I/O cells (read the fit report) and SDRAM_CLK is a PLL output.
