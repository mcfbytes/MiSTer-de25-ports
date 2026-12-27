# SPDX-License-Identifier: GPL-3.0-or-later
# The Archimedes core's constraints on the DE25-Nano, read after the shell's (de25/files_de25.qip). Archie.sdc, ported:
# derive_pll_clocks is de25.sdc's, and the groups against the shell's clocks are de25_lw.sdc's. The names are the IOPLLs'.
# Core: de25_pll_core outclk0 clk_mem (126 MHz), outclk1 clk_sys (42 MHz), outclk2 SDRAM_CLK only.
# Video: four fixed clocks through one selector (de25/rtl/video_clk.sv), asynchronous to the core and exclusive.
set archie_mem [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
set archie_sys [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
set archie_c96 [get_clocks -nowarn {*|emu|video_clk|pll_vid|de25_pll_vid_outclk0}]
set archie_c48 [get_clocks -nowarn {*|emu|video_clk|pll_vid|de25_pll_vid_outclk1}]
set archie_c50 [get_clocks -nowarn {*|emu|video_clk|pll_vid_alt|de25_pll_vid_alt_outclk*}]
set archie_c72 [get_clocks -nowarn {*|emu|video_clk|pll_vid_alt2|de25_pll_vid_alt2_outclk*}]
set archie_n {}
foreach c [list $archie_mem $archie_sys $archie_c96 $archie_c48 $archie_c50 $archie_c72] { lappend archie_n [get_collection_size $c] }
if {$archie_n ne {1 1 1 1 1 1}} {
	post_message -type critical_warning "Archie_DE25.sdc: clocks found (mem sys 96 48 50.35 72): $archie_n, 1 of each expected; no constraint of this file on them is applied"
} else {
	set_clock_groups -asynchronous -group [get_clocks {*|emu|pll|pll_core|de25_pll_core_outclk*}] -group [get_clocks {*|emu|video_clk|pll_vid*|de25_pll_vid*_outclk*}]
	set_clock_groups -logically_exclusive -group $archie_c96 -group $archie_c48 -group $archie_c50 -group $archie_c72

	# clk_sys to clk_mem has two clk_mem clocks, as on the DE10: rtl/sdram.v samples a request two clocks after clk_sys's
	# edge and uses the address and data later still. The marker of that edge itself has one (de25/NOTES.md, "SDRAM").
	set_multicycle_path -from $archie_sys -to $archie_mem -setup 2
	set_multicycle_path -from $archie_sys -to $archie_mem -hold 1
	set archie_t [get_registers -nowarn {*|emu|SDRAM|wb_t}]
	if {[get_collection_size $archie_t] == 1} {
		set_multicycle_path -from $archie_t -to $archie_mem -setup 1
		set_multicycle_path -from $archie_t -to $archie_mem -hold 0
	} else {
		post_message -type critical_warning "Archie_DE25.sdc: [get_collection_size $archie_t] registers match wb_t, 1 expected: the request sampler has a false two-clock exception"
	}
}

# the PLLs' locked outputs are asynchronous: the first of two flops samples them
foreach archie_p {{*|emu|SDRAM|rst_s[0]} {*|emu|video_clk|lock_s[0]}} {
	set archie_r [get_registers -nowarn $archie_p]
	if {[get_collection_size $archie_r] == 1} {
		set_false_path -to $archie_r
	} else {
		post_message -type critical_warning "Archie_DE25.sdc: no register $archie_p: its constraint is not applied"
	}
}
