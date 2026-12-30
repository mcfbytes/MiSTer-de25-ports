# SPDX-License-Identifier: GPL-3.0-or-later
# The core's constraints on the DE25-Nano, from JTFRAME's de25 target; Simpsons.sdc has the DE10's
# de25_pll_core: outclk0 48 MHz, outclk1 24 MHz, outclk2 96 MHz, outclk3 the SDRAM's clock
set sim_sdck [get_clocks -nowarn {*|emu|u_jtframe|pll|pll_core|de25_pll_core_outclk3}]
if {[get_collection_size $sim_sdck] != 1} {
	post_message -type critical_warning "simpsons.sdc: no clock *|emu|u_jtframe|pll|pll_core|de25_pll_core_outclk3: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $sim_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2, page 22 of its sheet: tAC 8 ns, tOH 1.8 ns (no load); inputs: setup 1.5 ns, hold 1 ns
	set_input_delay  -clock SDRAM_CLK -max 8.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	set sim_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQMH SDRAM_DQML SDRAM_DQ[*] SDRAM_nCAS SDRAM_nCS SDRAM_nCS2 SDRAM_nRAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 1.5  $sim_sdout
	set_output_delay -clock SDRAM_CLK -min -1.0 $sim_sdout
}

# the PLL's lock, asynchronous, into its two flops
set_false_path -to [get_registers -nowarn {*|emu|u_jtframe|locked_s[*]}]
