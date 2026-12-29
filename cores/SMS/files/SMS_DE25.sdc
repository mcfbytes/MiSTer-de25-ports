# SPDX-License-Identifier: GPL-3.0-or-later
# SMS's own constraints on the DE25-Nano, read after the shell's. Two clock families reach the core through the two
# selectors in de25/rtl/pll.sv; they never run at once:
#   PAL  de25_pll_core outclk0 clk_sys, outclk1 the SDRAM clock (cascade, de25/core_up)
#   NTSC de25_pll_vid  outclk0 clk_sys, outclk1 the SDRAM clock (de25/vid_mhz)

proc sms_clks {pat} {
	set c [get_clocks -nowarn $pat]
	if {[get_collection_size $c] != 2} {
		post_message -type critical_warning "SMS_DE25.sdc: [get_collection_size $c] clocks match $pat, 2 expected"
	}
	return $c
}
set sms_pal  [sms_clks {*|emu|pll|pll_core|de25_pll_core_outclk*}]
set sms_ntsc [sms_clks {*|emu|pll|pll_vid|de25_pll_vid_outclk*}]
if {[get_collection_size $sms_pal] > 0 && [get_collection_size $sms_ntsc] > 0} {
	set_clock_groups -logically_exclusive -group $sms_pal -group $sms_ntsc
}

# first flops of synchronisers, and the selectors' select (moved only while nothing depends on the clocks)
proc sms_fp_to {pat what} {
	set k [get_keepers -nowarn $pat]
	if {[get_collection_size $k] == 0} {
		post_message -type critical_warning "SMS_DE25.sdc: no keeper $pat ($what): its constraint is not applied"
	} else { set_false_path -to $k }
}
sms_fp_to {*|emu|pll|ts0[0]}    "clk_sys toggle"
sms_fp_to {*|emu|pll|ts1[0]}    "SDRAM clock toggle"
sms_fp_to {*|emu|pll|s_pal[0]}  "PAL lock"
sms_fp_to {*|emu|pll|s_ntsc[0]} "NTSC lock"
sms_fp_to {*|emu|pll|s_park[0]} "SDRAM parked"
sms_fp_to {*|emu|pll|s_want[0]} "TV system"
sms_fp_to {*|emu|sms_ce|hs[0]}  "hold"
sms_fp_to {*|emu|ram|init_s[0]} "lock to the SDRAM controller"
set sms_sel [get_keepers -nowarn {*|emu|pll|sel}]
if {[get_collection_size $sms_sel] == 0} {
	post_message -type critical_warning "SMS_DE25.sdc: no keeper pll|sel: the selectors' select is timed"
} else { set_false_path -from $sms_sel }
