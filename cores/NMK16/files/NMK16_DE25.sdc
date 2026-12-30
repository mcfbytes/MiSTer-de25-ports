# SPDX-License-Identifier: GPL-3.0-or-later
# The four NMK16 projects' constraints on the DE25-Nano: what NMK16_{Afega,Gunnail,Macross2,Raphero}.sdc have in common, with instance
# paths for Quartus Prime Pro, read after de25.sdc. The paths are read from the source, not from a netlist: the first build must show
# no critical warning from this file.

set nmk_sys  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
set nmk_ram  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
set nmk_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk2}]
set nmk_vid  [get_clocks -nowarn {*|emu|pll_video|pll_vid|de25_pll_vid*_outclk0}]
if {[get_collection_size $nmk_sys] != 1 || [get_collection_size $nmk_ram] != 1 || [get_collection_size $nmk_sdck] != 1 || [get_collection_size $nmk_vid] != 1} {
	post_message -type critical_warning "NMK16_DE25.sdc: the core's clocks are not found: the SDRAM pins are not constrained, the clocks are not apart"
} else {
	# ---- the SDRAM's pins. SDRAM_CLK is outclk2 of the core's PLL (de25/core_mhz; de25/NOTES.md, "Phase")
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $nmk_sdck] [get_ports {SDRAM_CLK}]
	# IS42VM16320G-6 at CL3: tAC 5.5 ns, tOH 1.8 ns taken, inputs: setup 1.5 ns, hold 1.0 ns. Board: 0 to 0.5 ns each way, an estimate
	set_input_delay  -clock SDRAM_CLK -max 6.5 [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8 [get_ports {SDRAM_DQ[*]}]
	# the controller takes a word on the second edge after the SDRAM's clock edge that puts it out
	set_multicycle_path -setup -end -from [get_clocks {SDRAM_CLK}] -to $nmk_ram 2
	set nmk_out [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 2.0  $nmk_out
	set_output_delay -clock SDRAM_CLK -min -1.5 $nmk_out
	# the controller drives the word one clock longer than its WRITE, so the pads' release has a clock more of hold
	set nmk_oe [get_registers -nowarn {*|emu|sdram_inst|sdram_dq_oe*}]
	if {[get_collection_size $nmk_oe] == 0} {
		post_message -type critical_warning "NMK16_DE25.sdc: no register sdram_inst|sdram_dq_oe: its hold exception is not applied"
	} else {
		set_multicycle_path -hold -end -from $nmk_oe -to [get_ports {SDRAM_DQ[*]}] 1
	}
	# upstream's exclusive groups: the core and the SDRAM controller meet by toggles through two flops, their data held (rtl/sdram_req.sv);
	# the video clock has its own PLL
	set_clock_groups -asynchronous -group $nmk_sys -group [add_to_collection [add_to_collection $nmk_ram $nmk_sdck] [get_clocks {SDRAM_CLK}]] -group $nmk_vid
}

# the PLL's locked output, two flops into the core's clock: the first flop samples an asynchronous signal
set nmk_lock [get_registers -nowarn {*|emu|pll|lock_s[0]}]
if {[get_collection_size $nmk_lock] == 0} {
	post_message -type critical_warning "NMK16_DE25.sdc: no register emu|pll|lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $nmk_lock
}

# CRT Adjust: crt_vsize writes o_active_cyc on the second clock of a line and uses it on the fourth (upstream's multicycle)
set nmk_ac [get_registers -nowarn {*|emu|crt_chain|u_vsize|o_active_cyc[*]}]
set nmk_ds [get_registers -nowarn {*|emu|crt_chain|u_vsize|o_de_start[*]}]
if {[get_collection_size $nmk_ac] == 0 || [get_collection_size $nmk_ds] == 0} {
	post_message -type critical_warning "NMK16_DE25.sdc: crt_chain|u_vsize: its multicycle is not applied"
} else {
	set_multicycle_path -setup 2 -from $nmk_ac -to $nmk_ds
	set_multicycle_path -hold  1 -from $nmk_ac -to $nmk_ds
}
