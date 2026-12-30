# SPDX-License-Identifier: GPL-3.0-or-later
# MCR3Scroll's own constraints on the DE25-Nano, read after the shell's: the SDRAM's pins, and rtl/FX68K/fx68k.sdc
# and rtl/mcr3scroll.sdc with this board's names.

# SDRAM_CLK is outclk2 of the core's PLL, 4.75 ns after the controller's clock; outclk3, 1.75 ns after that, takes the data (de25/core_mhz)
set scr_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk2}]
set scr_cap  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk3}]
if {[get_collection_size $scr_sdck] != 1 || [get_collection_size $scr_cap] != 1} {
	post_message -type critical_warning "MCR3Scroll_DE25.sdc: no clocks *|emu|pll|pll_core|de25_pll_core_outclk2 and 3: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $scr_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns, tOH 1.8 ns; inputs: setup 1.5 ns, hold 1 ns. 0 to 0.5 ns for each way on the board, an estimate;
	# read data get 0.5 ns more: on other boards of this kind they came about 1 ns later than timing analysis says.
	# The chip gives a word from an edge at 4.75 ns on; outclk3's edge at 6.5 ns still takes the word before it, the one at 19 ns
	# takes this one (rtl/sdram.sv, tb/de25/mcr3_sdram.sh). The hold check stays on the edge at 6.5 ns.
	set_multicycle_path -setup -end -from [get_clocks {SDRAM_CLK}] -to $scr_cap 2
	set_input_delay  -clock SDRAM_CLK -max 9.5  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	set scr_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 2.0  $scr_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $scr_sdout
}

# the PLL's lock on its way into the controller's clock (Arcade-MCR3Scroll.sv)
set scr_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $scr_lock] == 0} {
	post_message -type critical_warning "MCR3Scroll_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $scr_lock
}

# scr_mc FROM TO: rtl/FX68K/fx68k.sdc's two clocks between registers of the 68000 that load on different enables. The enables
# are 2 and 3 clocks apart (40 MHz for 8). Its *fx68k:* prefix names nothing in Quartus Prime Pro: the instance does.
proc scr_mc {from to} {
	set f [get_keepers -nowarn $from]
	set t [get_keepers -nowarn $to]
	if {[get_collection_size $f] == 0 || [get_collection_size $t] == 0} {
		post_message -type critical_warning "MCR3Scroll_DE25.sdc: no $from or no $to: its multicycle is not applied"
		return
	}
	set_multicycle_path -start -setup -from $f -to $t 2
	set_multicycle_path -start -hold  -from $f -to $t 1
}
scr_mc {*|emu|mcr3scroll|csd|fx68k_inst|Ir[*]} {*|emu|mcr3scroll|csd|fx68k_inst|microAddr[*]}
scr_mc {*|emu|mcr3scroll|csd|fx68k_inst|Ir[*]} {*|emu|mcr3scroll|csd|fx68k_inst|nanoAddr[*]}
scr_mc {*|emu|mcr3scroll|csd|fx68k_inst|nanoLatch[*]} {*|emu|mcr3scroll|csd|fx68k_inst|excUnit|alu|pswCcr[*]}
scr_mc {*|emu|mcr3scroll|csd|fx68k_inst|excUnit|alu|oper[*]} {*|emu|mcr3scroll|csd|fx68k_inst|excUnit|alu|pswCcr[*]}

# rtl/mcr3scroll.sdc: the picture's measured sizes, slow levels that Main reads
set scr_vid [get_keepers -nowarn {*|emu|hps_io|video_calc|vid_*}]
set scr_vdo [get_keepers -nowarn {*|emu|hps_io|video_calc|dout[*]}]
if {[get_collection_size $scr_vid] == 0 || [get_collection_size $scr_vdo] == 0} {
	post_message -type critical_warning "MCR3Scroll_DE25.sdc: no registers in emu|hps_io|video_calc: their false path is not applied"
} else {
	set_false_path -from $scr_vid -to $scr_vdo
}
