# SPDX-License-Identifier: GPL-3.0-or-later
# The C64 core's own constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip). C64.qsf has no core SDC:
# the DE10 leaves every path between the outputs of its one PLL timed, and so does this file. The core's clocks:
#   PAL  de25_pll_core outclk0 clk64, outclk1 clk_sys, outclk2 the SDRAM clock (de25/core_mhz)
#   NTSC de25_pll_vid  outclk0 clk64, outclk1 clk_sys, outclk2 the SDRAM clock (de25/vid_mhz)
#   OPL  de25_pll_core outclk3 clk48, at one rate whichever family runs (de25/NOTES.md, "Clocks")

proc c64_clks {pat n what} {
	set c [get_clocks -nowarn $pat]
	if {[get_collection_size $c] != $n} {
		post_message -type critical_warning "C64_DE25.sdc: [get_collection_size $c] clocks match $pat ($what), $n expected"
	}
	return $c
}
set c64_pal  [c64_clks {*|emu|pll|pll_core|de25_pll_core_outclk0 *|emu|pll|pll_core|de25_pll_core_outclk1 *|emu|pll|pll_core|de25_pll_core_outclk2} 3 "PAL"]
set c64_ntsc [c64_clks {*|emu|pll|pll_vid|de25_pll_vid_outclk*} 3 "NTSC"]
set c64_opl  [c64_clks {*|emu|pll|pll_core|de25_pll_core_outclk3} 1 "OPL"]
# the two families reach the core through de25/rtl/pll.sv's selectors and never run at once
if {[get_collection_size $c64_pal] > 0 && [get_collection_size $c64_ntsc] > 0} {
	set_clock_groups -logically_exclusive -group $c64_pal -group $c64_ntsc
	# clk48 comes from another VCO than NTSC's clk_sys, so it is asynchronous to both families: every crossing goes
	# through c64_opl_a5.sv's cells, whose names sys/lw_bridge.sdc bounds (*_lwgray*, *_lwx*, *|lws0_*, *|lwsrc_*, *|lwq_*)
	if {[get_collection_size $c64_opl] > 0} {
		set_clock_groups -asynchronous -group $c64_opl -group [add_to_collection $c64_pal $c64_ntsc]
	}
}

proc c64_fp_to {pat what} {
	set k [get_registers -nowarn $pat]
	if {[get_collection_size $k] == 0} {
		post_message -type critical_warning "C64_DE25.sdc: no register $pat ($what): its constraint is not applied"
	} else { set_false_path -to $k }
}
# first flops of synchronisers (de25/rtl/pll.sv, c64.sv, rtl/sdram.v)
c64_fp_to {*|emu|pll|ts0[0]}      "clk64 toggle"
c64_fp_to {*|emu|pll|ts1[0]}      "clk_sys toggle"
c64_fp_to {*|emu|pll|ts2[0]}      "SDRAM clock toggle"
c64_fp_to {*|emu|pll|s_pal[0]}    "PAL lock"
c64_fp_to {*|emu|pll|s_ntsc[0]}   "NTSC lock"
c64_fp_to {*|emu|pll|s_park[0]}   "SDRAM parked"
c64_fp_to {*|emu|pll|s_idle[0]}   "DDR idle"
c64_fp_to {*|emu|pll|s_want[0]}   "TV system"
c64_fp_to {*|emu|lock_s[0]}       "lock to clk_sys"
c64_fp_to {*|emu|quiesce_s[0]}    "quiesce to clk_sys"
c64_fp_to {*|emu|sdram|init_s[0]} "lock to the SDRAM controller"
# the selectors' select moves only while the core is in reset and both memories are idle
set c64_sel [get_registers -nowarn {*|emu|pll|sel}]
if {[get_collection_size $c64_sel] == 0} {
	post_message -type critical_warning "C64_DE25.sdc: no register pll|sel: the selectors' select is timed"
} else { set_false_path -from $c64_sel }

# the OPL program FIFO's two Gray pointers: every bit of a step within 5 ns, a pointer at a time (as ddr_axi4's)
foreach c64_g {ofw_lwgray ofr_lwgray} {
	set c64_s [get_registers -nowarn "*|emu|opl_inst|*|${c64_g}*"]
	set c64_d [get_registers -nowarn "*|emu|opl_inst|*|[string range $c64_g 0 2]_sync|lws0_*"]
	if {[get_collection_size $c64_s] > 0 && [get_collection_size $c64_d] > 0} {
		set_max_skew -from $c64_s -to $c64_d 5.0
	} else {
		post_message -type critical_warning "C64_DE25.sdc: the OPL FIFO's $c64_g has [get_collection_size $c64_s] sources and [get_collection_size $c64_d] first stages: unbounded"
	}
}
