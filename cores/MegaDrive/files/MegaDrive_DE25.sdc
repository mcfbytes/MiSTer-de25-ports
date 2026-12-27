# SPDX-License-Identifier: GPL-3.0-or-later
# The Mega Drive core's own constraints on the DE25-Nano (MegaDrive.sdc with this board's names), read after the shell's.
# Two clock families reach the core through the selectors of de25/rtl/pll.sv, and never run at once:
#   NTSC de25_pll_vid  outclk0 clk_53m, outclk1 clk_107m, outclk2 the SDRAM clock (de25/vid_mhz)
#   PAL  de25_pll_core outclk0 clk_53m, outclk1 clk_107m, outclk2 the SDRAM clock (de25/core_up)

proc md_keep {pat what} {
	set k [get_keepers -nowarn $pat]
	if {[get_collection_size $k] == 0} {
		post_message -type critical_warning "MegaDrive_DE25.sdc: no keeper $pat ($what): its constraint is not applied"
	}
	return $k
}

set md_pal  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]
set md_ntsc [get_clocks -nowarn {*|emu|pll|pll_vid|de25_pll_vid_outclk*}]
if {[get_collection_size $md_pal] == 3 && [get_collection_size $md_ntsc] == 3} {
	set_clock_groups -logically_exclusive -group $md_pal -group $md_ntsc
} else {
	post_message -type critical_warning "MegaDrive_DE25.sdc: [get_collection_size $md_pal] PAL and [get_collection_size $md_ntsc] NTSC clocks, 3 and 3 expected"
}

# MegaDrive.sdc: psg_iir registers only load on ce_flt, a 7 MHz enable on clk_sys
set md_iir  [md_keep {*|psg_iir|*} "the PSG filter"]
set md_iiro [md_keep {*|psg_iir|*intreg*} "the PSG filter's integrators"]
if {[get_collection_size $md_iir] > 0 && [get_collection_size $md_iiro] > 0} {
	set_multicycle_path -from $md_iir -to $md_iiro -setup 2
	set_multicycle_path -from $md_iir -to $md_iiro -hold 1
}

# DE25 only: the first flop of each synchroniser between CLK_50M and the core's clocks (the region switch)
foreach p {{*|emu|pll|s_*[0]} {*|emu|pll|ts?[0]} {*|emu|md_hold|hs[0]} {*|emu|cartridge|sdram|init_s[0]} {*|emu|cartridge|sdram|qu_s[0]}} {
	set k [md_keep $p "a synchroniser"]
	if {[get_collection_size $k] > 0} { set_false_path -to $k }
}
