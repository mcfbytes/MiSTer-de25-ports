# SPDX-License-Identifier: GPL-3.0-or-later
# The Intellivision core's constraints on the DE25-Nano, read after the shell's. The DE10 project has none of its own.
# Two clock families reach the core through the region selectors (de25/rtl/pll.sv):
#   NTSC  *|emu|pll|pll_core|de25_pll_core_outclk<n>    PAL  *|emu|pll|pll_vid|de25_pll_vid_outclk<n>
#   n = 0 clk_sys, 1 the SDRAM chip's clock (the same rate, at its phase)
# Each family is one VCO; the two never run at once (de25/NOTES.md, "Clocks").

set intv_ntsc [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]
set intv_pal  [get_clocks -nowarn {*|emu|pll|pll_vid|de25_pll_vid_outclk*}]
foreach {intv_c intv_n} [list $intv_ntsc NTSC $intv_pal PAL] {
	if {[get_collection_size $intv_c] != 2} {
		post_message -type critical_warning "Intv_DE25.sdc: [get_collection_size $intv_c] $intv_n clocks, 2 expected"
	}
}
if {[get_collection_size $intv_ntsc] > 0 && [get_collection_size $intv_pal] > 0} {
	set_clock_groups -logically_exclusive -group $intv_ntsc -group $intv_pal
}

# levels taken into another clock by two or three flops: the first flop of each samples an asynchronous signal
foreach intv_p {*|emu|pll|ts0[*] *|emu|pll|s_ntsc[0] *|emu|pll|s_pal[0] *|emu|pll|s_want[0] *|emu|pll_lock_s[0]} {
	set intv_r [get_registers -nowarn $intv_p]
	if {[get_collection_size $intv_r] == 0} {
		post_message -type critical_warning "Intv_DE25.sdc: no register $intv_p (a synchroniser): its false path is not applied"
	} else {
		set_false_path -to $intv_r
	}
}
