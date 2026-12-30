# SPDX-License-Identifier: GPL-3.0-or-later
# The dual-SDRAM revision's own constraints, read after Saturn_DE25.sdc: the module's clock, clk_ram inverted at each of
# the four rates (de25_sdram2_clk; de25/de25_sdram2.sdc), which belongs to its rate

set sat2_groups {}
foreach sat_p {pll_core pll_vid pll_vid_alt pll_vid_alt2} {
	set sat_k [de25_sdram2_timing "*|emu|pll|${sat_p}|de25_${sat_p}_outclk1"]
	if {$sat_k ne {}} {
		lappend sat2_groups -group [add_to_collection [get_clocks "*|emu|pll|${sat_p}|de25_${sat_p}_outclk*"] [get_clocks $sat_k]]
	}
}
if {[llength $sat2_groups] > 2} { set_clock_groups -logically_exclusive {*}$sat2_groups }
sat_to {*|emu|sdram2|q_s[0]} "the module's quiesce"
sat_to {*|emu|sdram2|en_s[0]} "the module's switch"
