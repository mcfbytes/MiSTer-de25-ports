# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/video_transport.sdc for the DE25-Nano (de25/NOTES.md, "Timing constraints"): the 98.32 MHz core clock and the 54 MHz video clock
# are asynchronous, the packet FIFO's Gray pointers are bounded. sys/lw_bridge.sdc adds their net delay and false path.

set gw_core [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]
set gw_vid  [get_clocks -nowarn {*|emu|video_pll|pll_vid|de25_pll_vid_outclk*}]
if {[get_collection_size $gw_core] == 0 || [get_collection_size $gw_vid] == 0} {
	post_message -type critical_warning "GameAndWatch_DE25.sdc: [get_collection_size $gw_core] core and [get_collection_size $gw_vid] video clocks found: the two are timed as related"
} else {
	set_clock_groups -asynchronous -group $gw_core -group $gw_vid
}

# Every bit of a Gray pointer's step arrives within 5 ns: less than half a period of the faster clock.
foreach {gw_from gw_to} {
	*|transport_fifo|wptr_lwgray* *|transport_fifo|w_sync|lws0_q*
	*|transport_fifo|rptr_lwgray* *|transport_fifo|r_sync|lws0_q*
} {
	set gw_s [get_registers -nowarn $gw_from]
	set gw_d [get_registers -nowarn $gw_to]
	if {[get_collection_size $gw_s] < 11 || [get_collection_size $gw_d] < 11} {
		post_message -type critical_warning "GameAndWatch_DE25.sdc: $gw_from to $gw_to: [get_collection_size $gw_s] and [get_collection_size $gw_d] registers, expected 11 each"
	}
	if {[get_collection_size $gw_s] > 0 && [get_collection_size $gw_d] > 0} { set_max_skew -from $gw_s -to $gw_d 5.0 }
}

# first flops of the synchronisers into clk_sys: the core PLL's lock, the framework's RESET, both PLLs' locks together
foreach gw_r {*|emu|core_locked_s[0] *|emu|core_reset_s[0] *|emu|video_mode_control|ready_meta} {
	set gw_d [get_registers -nowarn $gw_r]
	if {[get_collection_size $gw_d] == 0} {
		post_message -type critical_warning "GameAndWatch_DE25.sdc: no register $gw_r"
	} else {
		set_false_path -to $gw_d
	}
}

# RESET and both PLLs' locks set the video transport's reset pipe asynchronously; clk_video_54 releases it. Only the set is cut
if {[get_collection_size [get_registers -nowarn {*|emu|video_transport_reset_pipe[*]}]] != 3} {
	post_message -type critical_warning "GameAndWatch_DE25.sdc: not three registers *|emu|video_transport_reset_pipe: its asynchronous set is timed"
} else {
	set_false_path -to [get_pins -compatibility_mode {*|emu|video_transport_reset_pipe[*]|clrn}]
}
