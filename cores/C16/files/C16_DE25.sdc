# SPDX-License-Identifier: GPL-3.0-or-later
# The C16 core's constraints on the DE25-Nano, read after the shell's. The DE10 project has none of its own.
# Two clock families reach the core through the selectors of de25/rtl/pll.sv:
#   PAL  *|emu|pll|pll_core|de25_pll_core_outclk<n>    NTSC  *|emu|pll|pll_vid|de25_pll_vid_outclk<n>
#   n = 0 clk_sys, 1 CLK_VIDEO (twice clk_sys), 2 a copy of clk_sys that drives nothing outside pll.sv
# Each family is one VCO; the two never run at once (de25/NOTES.md, "Clocks").

proc c16_clks {pat what} {
	set c [get_clocks -nowarn $pat]
	if {[get_collection_size $c] != 3} {
		post_message -type critical_warning "C16_DE25.sdc: [get_collection_size $c] $what clocks match $pat, 3 expected"
	}
	return $c
}
set c16_pal  [c16_clks {*|emu|pll|pll_core|de25_pll_core_outclk*} PAL]
set c16_ntsc [c16_clks {*|emu|pll|pll_vid|de25_pll_vid_outclk*} NTSC]
if {[get_collection_size $c16_pal] > 0 && [get_collection_size $c16_ntsc] > 0} {
	set_clock_groups -logically_exclusive -group $c16_pal -group $c16_ntsc
}

# levels taken into another clock by two or three flops: the first flop of each samples an asynchronous signal
foreach {c16_p c16_w} {
	{*|emu|pll|ts0[0]}         "clk_sys toggle"
	{*|emu|pll|ts1[0]}         "CLK_VIDEO toggle"
	{*|emu|pll|ts2[0]}         "third clock's toggle"
	{*|emu|pll|s_pal[0]}       "PAL lock"
	{*|emu|pll|s_ntsc[0]}      "NTSC lock"
	{*|emu|pll|s_park[0]}      "core at rest"
	{*|emu|pll|s_idle[0]}      "DDR idle"
	{*|emu|pll|s_want[0]}      "TV standard"
	{*|emu|quiesce_r[0]}       "quiesce to the core"
} {
	set c16_k [get_registers -nowarn $c16_p]
	if {[get_collection_size $c16_k] == 0} {
		post_message -type critical_warning "C16_DE25.sdc: no register $c16_p ($c16_w): its false path is not applied"
	} else {
		set_false_path -to $c16_k
	}
}
# the selectors take their select into each input's own clock before it acts
set c16_sel [get_registers -nowarn {*|emu|pll|sel}]
if {[get_collection_size $c16_sel] == 0} {
	post_message -type critical_warning "C16_DE25.sdc: no register pll|sel: the selectors' select is timed"
} else {
	set_false_path -from $c16_sel
}
