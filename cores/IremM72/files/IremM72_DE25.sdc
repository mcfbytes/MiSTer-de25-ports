# SPDX-License-Identifier: GPL-3.0-or-later
# IremM72's own constraints on the DE25-Nano: the DE10's Arcade-IremM72.sdc with instance names (no entity prefixes here).
# The V30 ucore advances on ce_cpu, never on two consecutive clk_32 edges: the reasoning is in Arcade-IremM72.sdc.

set v30u_regs [add_to_collection \
                   [get_registers -nowarn {*|m72|v30|u_core|u_eu|*}] \
                   [get_registers -nowarn {*|m72|v30|u_core|u_biu|*}]]

# The save-state read mux is clocked unconditionally, so it is genuinely
# single-cycle in both directions and is removed for the same reason.
set v30u_ssrd [add_to_collection \
                   [get_registers -nowarn {*|m72|v30|u_core|u_biu|ss_rdata[*]}] \
                   [get_registers -nowarn {*|m72|v30|u_core|u_eu|ss_rdata[*]}]]

set v30u_ce [remove_from_collection $v30u_regs $v30u_ssrd]

if {[get_collection_size $v30u_ce] > 0} {
    set_multicycle_path -setup 2 -from $v30u_ce -to $v30u_ce
    set_multicycle_path -hold  1 -from $v30u_ce -to $v30u_ce
    post_message -type info \
        "IremM72_DE25.sdc: ucore CE multicycle 2/1 applied to\
         [get_collection_size $v30u_ce] ce-gated v30u registers\
         ([get_collection_size $v30u_ssrd] ss_rdata left at the default check)"
} else {
    post_message -type critical_warning "IremM72_DE25.sdc: no v30u register by these names: the ucore CE multicycle is not applied"
}

# Three clock sets, one at a time behind de25/rtl/pll.sv's selectors: outclk0 the 96 MHz clock's, outclk1 the 32 MHz clock's,
# outclk2 the SDRAM pin's (de25/core_mhz, vid_mhz, vid_alt_mhz). de25_lw.sdc cuts emu's clocks from the shell's.
set m72_name {55 pll_core|de25_pll_core 57 pll_57|de25_pll_vid 60 pll_60|de25_pll_vid_alt}
set m72_excl {}
foreach {m72_r m72_p} $m72_name {
	set m72_all [get_clocks -nowarn "*|emu|pll|${m72_p}_outclk*"]
	if {[get_collection_size $m72_all] != 3} {
		post_message -type critical_warning "IremM72_DE25.sdc: [get_collection_size $m72_all] clocks of the $m72_r Hz set, 3 expected"
	} else { lappend m72_excl -group $m72_all }
}
if {[llength $m72_excl] == 6} { set_clock_groups -logically_exclusive {*}$m72_excl }

set m72_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nCS2 SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
# the controller drives the word one clock longer than its WRITE, so the pads' release has a clock more of hold
set m72_oe [get_registers -nowarn {*|emu|sdram|dq_oe*}]
if {[get_collection_size $m72_oe] == 0} {
	post_message -type critical_warning "IremM72_DE25.sdc: no register emu|sdram|dq_oe: its hold exception is not applied"
}
set m72_pins {}
foreach {m72_r m72_p} $m72_name {
	set m72_sdck [get_clocks -nowarn "*|emu|pll|${m72_p}_outclk2"]
	set m72_clk  [get_clocks -nowarn "*|emu|pll|${m72_p}_outclk0"]
	if {[get_collection_size $m72_sdck] != 1 || [get_collection_size $m72_clk] != 1} {
		post_message -type critical_warning "IremM72_DE25.sdc: the $m72_r Hz set's clocks are not found: the SDRAM pins are not constrained at that rate"
		continue
	}
	set m72_pin SDRAM_CLK_$m72_r
	create_generated_clock -add -name $m72_pin -master_clock $m72_sdck -source [get_clock_info -targets $m72_sdck] [get_ports {SDRAM_CLK}]
	lappend m72_pins -group [add_to_collection [get_clocks $m72_pin] [get_clocks "*|emu|pll|${m72_p}_outclk*"]]

	# IS42VM16320G-6 at CL3: tAC 5.5 ns, tOH 2.5 ns, inputs: setup 1.5 ns, hold 1.0 ns. Board: 0 to 0.5 ns each way, an estimate.
	set_input_delay  -add_delay -clock $m72_pin -max 6.5  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -add_delay -clock $m72_pin -min 2.5  [get_ports {SDRAM_DQ[*]}]
	# the controller takes a word on the second edge after the SDRAM's clock edge that puts it out
	set_multicycle_path -setup -end -from [get_clocks $m72_pin] -to $m72_clk 2
	set_output_delay -add_delay -clock $m72_pin -max 2.0  $m72_sdout
	set_output_delay -add_delay -clock $m72_pin -min -1.5 $m72_sdout
	# in the fitter only, 0.2 ns more hold than the sign-off asks: these registers are in the fabric (de25/sdram_out.tcl)
	if {[info exists ::quartus(nameofexecutable)] && $::quartus(nameofexecutable) eq "quartus_fit"} {
		set_clock_uncertainty -hold -add 0.200 -from $m72_clk -to [get_clocks $m72_pin]
	}
	if {[get_collection_size $m72_oe] > 0} {
		set_multicycle_path -hold -end -from $m72_oe -to [get_clocks $m72_pin] 1
	}
}
if {[llength $m72_pins] == 6} { set_clock_groups -logically_exclusive {*}$m72_pins }

# the PLL's lock into CLK_50M and from there into the SDRAM's clock: the first flops sample asynchronous signals
set m72_lock [get_registers -nowarn {*|emu|locked_meta *|emu|sdr_lock_s[0]}]
if {[get_collection_size $m72_lock] != 2} {
	post_message -type critical_warning "IremM72_DE25.sdc: not both of emu|locked_meta and emu|sdr_lock_s\[0\] found: their false paths"
}
if {[get_collection_size $m72_lock] > 0} { set_false_path -to $m72_lock }

proc m72_fp_to {pat what} {
	set k [get_registers -nowarn $pat]
	if {[get_collection_size $k] == 0} {
		post_message -type critical_warning "IremM72_DE25.sdc: no register $pat ($what): its false path is not applied"
	} else { set_false_path -to $k }
}
# a change of rate: first flops of synchronisers (de25/rtl/pll.sv, Arcade-IremM72.sv)
foreach {m72_a m72_b} {
	{*|emu|pll|ts0[0]} "96 MHz toggle" {*|emu|pll|ts1[0]} "32 MHz toggle" {*|emu|pll|ts2[0]} "SDRAM clock toggle"
	{*|emu|pll|s_la[0]} "lock" {*|emu|pll|s_lb[0]} "57 Hz lock" {*|emu|pll|s_lc[0]} "60 Hz lock"
	{*|emu|pll|s_park[0]} "SDRAM parked" {*|emu|pll|w0[*]} "rate wanted" {*|emu|rate_hold_s[0]} "hold" {*|emu|rate_s0[*]} "rate that runs"
} { m72_fp_to $m72_a $m72_b }
# the selectors' selects move only while the machine is paused and the SDRAM parked
set m72_sel [get_registers -nowarn {*|emu|pll|s60 *|emu|pll|away}]
if {[get_collection_size $m72_sel] != 2} {
	post_message -type critical_warning "IremM72_DE25.sdc: not both of pll|s60 and pll|away found: the selectors' selects are timed"
}
if {[get_collection_size $m72_sel] > 0} { set_false_path -from $m72_sel }
