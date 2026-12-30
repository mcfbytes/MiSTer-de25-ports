# SPDX-License-Identifier: GPL-3.0-or-later
# The setup and hold slack of a finished fit at all four CPU clocks, which the fit makes for the first alone
# (Atomiswave_DE25.sdc). usage: quartus_sta -t de25/tools_aw/cpu_slack.tcl Atomiswave_DE25 output_files/cpu_slack.txt
lassign $::quartus(args) rev out
project_open $rev -revision $rev
create_timing_netlist
set ::aw_all_cpu_clocks 1
read_sdc
set f [open $out w]
foreach_in_collection oc [get_available_operating_conditions] {
	set_operating_conditions $oc
	update_timing_netlist
	foreach_in_collection c [get_clocks {*|emu|u_cpuclk|u_pll|pll_vid|de25_pll_vid_outclk* *|emu|pll|pll_core|de25_pll_core_outclk0}] {
		foreach kind {setup hold} {
			set s "none"
			foreach_in_collection p [get_timing_paths -$kind -npaths 1 -to_clock $c] { set s [get_path_info -slack $p] }
			puts $f [format "%-40s %-6s %8s  %s" [get_operating_conditions_info $oc -display_name] $kind $s [get_clock_info -name $c]]
		}
	}
	if {[catch {report_timing -setup -npaths 5 -detail full_path -append -file $out.paths -to_clock [get_clocks {*de25_pll_vid_outclk0 *de25_pll_vid_outclk3}]} e]} { puts $e }
}
close $f
project_close
