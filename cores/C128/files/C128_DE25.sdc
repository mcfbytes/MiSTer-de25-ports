# SPDX-License-Identifier: GPL-3.0-or-later
# The C128 core's own constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip): c128.sdc for this board
# (de25/NOTES.md, "SDC"). The core's clocks, which reach CLK_VIDEO through one more selector (de25/rtl/pll_c128.sv):
#   PAL  de25_pll_core outclk0 clk64, outclk1 clk_sys, outclk2 the SDRAM clock (de25/core_mhz)
#   NTSC de25_pll_vid  outclk0 clk64, outclk1 clk_sys, outclk2 the SDRAM clock (de25/vid_mhz)
#   VDC  de25_pll_vid_alt outclk0 64 MHz, outclk1 clk_vdc 32 MHz, in both regions (de25/vid_alt_mhz)
#   OPL  de25_pll_core outclk3 clk48, at one rate whichever family runs (de25/NOTES.md, "Clocks")

proc c128_clks {pat n what} {
	set c [get_clocks -nowarn $pat]
	if {[get_collection_size $c] != $n} {
		post_message -type critical_warning "C128_DE25.sdc: [get_collection_size $c] clocks match $pat ($what), $n expected"
	}
	return $c
}
set c128_pal  [c128_clks {*|emu|pll|pll_core|de25_pll_core_outclk0 *|emu|pll|pll_core|de25_pll_core_outclk1 *|emu|pll|pll_core|de25_pll_core_outclk2} 3 "PAL"]
set c128_ntsc [c128_clks {*|emu|pll|pll_vid|de25_pll_vid_outclk*} 3 "NTSC"]
set c128_opl  [c128_clks {*|emu|pll|pll_core|de25_pll_core_outclk3} 1 "OPL"]
set c128_vdc  [c128_clks {*|emu|pll_vdc|pll_vdc_i|de25_pll_vid_alt_outclk*} 2 "VDC"]
# the two families reach the core through de25/rtl/pll.sv's selectors and never run at once
if {[get_collection_size $c128_pal] > 0 && [get_collection_size $c128_ntsc] > 0} {
	set_clock_groups -logically_exclusive -group $c128_pal -group $c128_ntsc
	# clk48 comes from another VCO than NTSC's clk_sys, so it is asynchronous to both families: every crossing goes
	# through c64_opl_a5.sv's cells, whose names sys/lw_bridge.sdc bounds (*_lwgray*, *_lwx*, *|lws0_*, *|lwsrc_*, *|lwq_*)
	if {[get_collection_size $c128_opl] > 0} {
		set_clock_groups -asynchronous -group $c128_opl -group [add_to_collection $c128_pal $c128_ntsc]
	}
}
# The VDC's clocks have no phase to the machine's. Every crossing is a synchroniser, a Gray bus, or a value held still
# behind a flag that takes at least one clock more (31 ns at clk_vdc, for the bus enable; two flops elsewhere): c128.sdc cuts them all, here they get a bound
# instead, so a held value is there before its flag. Same-clock paths of CLK_VIDEO meet their own, shorter, check.
proc c128_cross {a b ns} {
	if {[get_collection_size $a] == 0 || [get_collection_size $b] == 0} { return }
	foreach {f t} [list $a $b $b $a] {
		set_max_delay -from $f -to $t $ns
		set_false_path -hold -from $f -to $t
	}
}
c128_cross $c128_pal  $c128_vdc 24.0
c128_cross $c128_ntsc $c128_vdc 24.0

# CLK_VIDEO is clk64 or the VDC's 64 MHz (pll_c128.sv's mux_vid), never both, and clk64 itself runs only the SDRAM controller:
# no register pair crosses between the two but the selector's own synchronisers. Gray buses are compared within one of them.
set c128_v64 [c128_clks {*|emu|pll_vdc|pll_vdc_i|de25_pll_vid_alt_outclk0} 1 "VDC's 64 MHz"]
set c128_c64 [c128_clks {*|emu|pll|pll_core|de25_pll_core_outclk0 *|emu|pll|pll_vid|de25_pll_vid_outclk0} 2 "clk64"]
if {[get_collection_size $c128_v64] == 1 && [get_collection_size $c128_c64] == 2} {
	set_clock_groups -logically_exclusive -group $c128_c64 -group $c128_v64
}

proc c128_fp_to {pat what} {
	set k [get_registers -nowarn $pat]
	if {[get_collection_size $k] == 0} {
		post_message -type critical_warning "C128_DE25.sdc: no register $pat ($what): its constraint is not applied"
	} else { set_false_path -to $k }
}
# first flops of synchronisers (de25/rtl/pll.sv, de25/rtl/pll_c128.sv, c128.sv, rtl/sdram.v, rtl/video_*.sv)
c128_fp_to {*|emu|pll|ts0[0]}      "clk64 toggle"
c128_fp_to {*|emu|pll|ts1[0]}      "clk_sys toggle"
c128_fp_to {*|emu|pll|ts2[0]}      "SDRAM clock toggle"
c128_fp_to {*|emu|pll|s_pal[0]}    "PAL lock"
c128_fp_to {*|emu|pll|s_ntsc[0]}   "NTSC lock"
c128_fp_to {*|emu|pll|s_park[0]}   "SDRAM parked"
c128_fp_to {*|emu|pll|s_idle[0]}   "DDR idle"
c128_fp_to {*|emu|pll|s_want[0]}   "TV system"
c128_fp_to {*|emu|lock_s[0]}       "lock to clk_sys"
c128_fp_to {*|emu|quiesce_s[0]}    "quiesce to CLK_VIDEO"
c128_fp_to {*|emu|sdram|init_s[0]} "lock to the SDRAM controller"
c128_fp_to {*|emu|video_switch|lock_s[0]}           "video clock's lock"
c128_fp_to {*|emu|video_switch|pll_video|s_vic[0]}  "picture choice to CLK_50M"
c128_fp_to {*|emu|video_switch|pll_video|s_src[0]}  "core PLLs' lock to CLK_50M"
c128_fp_to {*|emu|fpga64|vdcReset_s[0]}             "reset to the VDC"
c128_fp_to {*|emu|video_switch|rst_vdc[0]}          "reset to the VDC picture's sync"
c128_fp_to {*|emu|dual_video|rst_vic[0]}            "reset to clk_sys"
c128_fp_to {*|emu|dual_video|rst_vdc[0]}            "reset to clk_vdc"
c128_fp_to {*|emu|dual_video|rst_vid[0]}            "reset to CLK_VIDEO"
# the selectors' select moves only while the core is in reset and both memories are idle
set c128_sel [get_registers -nowarn {*|emu|pll|sel}]
if {[get_collection_size $c128_sel] == 0} {
	post_message -type critical_warning "C128_DE25.sdc: no register pll|sel: the selectors' select is timed"
} else { set_false_path -from $c128_sel }
# CLK_VIDEO's select: the selector itself takes it into each clock
set c128_vsel [get_registers -nowarn {*|emu|video_switch|pll_video|vsel}]
if {[get_collection_size $c128_vsel] == 0} {
	post_message -type critical_warning "C128_DE25.sdc: no register pll_video|vsel: the video selector's select is timed"
} else { set_false_path -from $c128_vsel }

# the Gray pointers of the OPL's program FIFO and of the VDC pixel FIFO: every bit of a step within 5 ns, a pointer at a
# time (as ddr_axi4's)
foreach {c128_i c128_g} {opl_inst ofw_lwgray opl_inst ofr_lwgray dual_video vfw_lwgray dual_video vfr_lwgray} {
	set c128_s [get_registers -nowarn "*|emu|${c128_i}|*|${c128_g}*"]
	set c128_d [get_registers -nowarn "*|emu|${c128_i}|*|[string range $c128_g 0 2]_sync|lws0_*"]
	if {[get_collection_size $c128_s] > 0 && [get_collection_size $c128_d] > 0} {
		set_max_skew -from $c128_s -to $c128_d 5.0
	} else {
		post_message -type critical_warning "C128_DE25.sdc: ${c128_i}'s $c128_g has [get_collection_size $c128_s] sources and [get_collection_size $c128_d] first stages: unbounded"
	}
}
