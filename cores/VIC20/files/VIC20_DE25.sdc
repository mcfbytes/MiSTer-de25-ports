# SPDX-License-Identifier: GPL-3.0-or-later
# The VIC20 core's constraints on the DE25-Nano, read after the shell's. The DE10 project has none of its own.
# Two clock families reach the core through the selectors of de25/rtl/pll.sv:
#   PAL  *|emu|pll|pll_core|de25_pll_core_outclk<n>    NTSC  *|emu|pll|pll_vid|de25_pll_vid_outclk<n>
#   n = 0 clk_sys, 1 CLK_VIDEO (twice clk_sys), 2 the SDRAM chip's clock (clk_sys at its phase)
# Each family is one VCO; the two never run at once (de25/NOTES.md, "Clocks").

proc vic_clks {pat what} {
	set c [get_clocks -nowarn $pat]
	if {[get_collection_size $c] != 3} {
		post_message -type critical_warning "VIC20_DE25.sdc: [get_collection_size $c] $what clocks match $pat, 3 expected"
	}
	return $c
}
set vic_pal  [vic_clks {*|emu|pll|pll_core|de25_pll_core_outclk*} PAL]
set vic_ntsc [vic_clks {*|emu|pll|pll_vid|de25_pll_vid_outclk*} NTSC]
if {[get_collection_size $vic_pal] > 0 && [get_collection_size $vic_ntsc] > 0} {
	set_clock_groups -logically_exclusive -group $vic_pal -group $vic_ntsc
}

# levels taken into another clock by two or three flops: the first flop of each samples an asynchronous signal
foreach {vic_p vic_w} {
	{*|emu|pll|ts0[0]}         "clk_sys toggle"
	{*|emu|pll|ts1[0]}         "CLK_VIDEO toggle"
	{*|emu|pll|ts2[0]}         "SDRAM clock toggle"
	{*|emu|pll|s_pal[0]}       "PAL lock"
	{*|emu|pll|s_ntsc[0]}      "NTSC lock"
	{*|emu|pll|s_park[0]}      "SDRAM parked"
	{*|emu|pll|s_idle[0]}      "DDR idle"
	{*|emu|pll|s_want[0]}      "TV mode"
	{*|emu|lock_s[0]}          "lock to the core"
	{*|emu|quiesce_r[0]}       "quiesce to the core"
} {
	set vic_k [get_registers -nowarn $vic_p]
	if {[get_collection_size $vic_k] == 0} {
		post_message -type critical_warning "VIC20_DE25.sdc: no register $vic_p ($vic_w): its false path is not applied"
	} else {
		set_false_path -to $vic_k
	}
}
# the selectors' select moves only while the core is stopped
set vic_sel [get_registers -nowarn {*|emu|pll|sel}]
if {[get_collection_size $vic_sel] == 0} {
	post_message -type critical_warning "VIC20_DE25.sdc: no register pll|sel: the selectors' select is timed"
} else {
	set_false_path -from $vic_sel
}
