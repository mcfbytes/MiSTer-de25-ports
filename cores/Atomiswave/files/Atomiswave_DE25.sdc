# SPDX-License-Identifier: GPL-3.0-or-later
# The Atomiswave core's constraints on the DE25-Nano (Atomiswave.sdc's, by this board's names), read after the shell's.
# Core clocks: *|emu|pll|pll_core|de25_pll_core_outclk0 (the machine, 81 MHz) and outclk1 (SDRAM_CLK only);
# *|emu|u_cpuclk|u_pll|pll_vid|de25_pll_vid_outclk0..3 (the SH-4: 73.636, 90, 101.25, 115.714 MHz, one at a time).

proc aw_clks {pat n what} {
	set c [get_clocks -nowarn $pat]
	if {[get_collection_size $c] != $n} {
		post_message -type critical_warning "Atomiswave_DE25.sdc: [get_collection_size $c] clocks match $pat ($what), $n expected"
	}
	return $c
}
proc aw_regs {pat what} {
	set r [get_registers -nowarn $pat]
	if {[get_collection_size $r] == 0} {
		post_message -type critical_warning "Atomiswave_DE25.sdc: no register $pat ($what): its constraint is not applied"
	}
	return $r
}

set aw_sys [aw_clks {*|emu|pll|pll_core|de25_pll_core_outclk*} 2 "the machine"]
set aw_cpu [aw_clks {*|emu|u_cpuclk|u_pll|pll_vid|de25_pll_vid_outclk*} 4 "the SH-4"]

# the two meet only in cpu_bridge.sv's dual-clock FIFOs and synchronisers, as Atomiswave.sdc
set_clock_groups -asynchronous -group $aw_cpu -group $aw_sys

# cpu_clk.sv's four clocks never run together. As upstream, the fit is made for and signed off at 73.6 MHz;
# de25/tools_aw/cpu_slack.tcl reports what the other three reach in the same fit
set aw_c [list]
foreach aw_k {0 1 2 3} { lappend aw_c [aw_clks "*|emu|u_cpuclk|u_pll|pll_vid|de25_pll_vid_outclk$aw_k" 1 "CPU clock $aw_k"] }
set_clock_groups -logically_exclusive -group [lindex $aw_c 0] -group [lindex $aw_c 1] -group [lindex $aw_c 2] -group [lindex $aw_c 3]
if {![info exists ::aw_all_cpu_clocks]} {
	foreach aw_k {1 2 3} {
		set_false_path -from [lindex $aw_c $aw_k]
		set_false_path -to [lindex $aw_c $aw_k]
	}
}

# cpu_clk.sv: the select and the enable move only while the clock is stopped; its choice, the hold and the lock come in,
# its busy and the timers' ratio go out, each through two flip-flops
set_false_path -from [aw_regs {*|u_cpuclk|cs[*]} "the CPU clock's select"]
set_false_path -from [aw_regs {*|u_cpuclk|ena} "the CPU clock's enable"]
foreach {aw_p aw_w} {{*|u_cpuclk|sel_s1[*]} "the choice" {*|u_cpuclk|hold_s1} "the hold" {*|u_cpuclk|lk_s1} "the lock" \
	{*|emu|ccb_s[0]} "busy" {*|u_bridge|pclk_s1[*]} "the timers' ratio"} {
	set_false_path -to [aw_regs $aw_p $aw_w]
}

# Atomiswave.sv: the machine PLL's lock, into two flip-flops
set_false_path -to [aw_regs {*|emu|lock_s[0]} "the machine PLL's lock"]
