# SPDX-License-Identifier: GPL-3.0-or-later
# SYSTEM.sdc for the DE25-Nano, read after the shell's (de25/NOTES.md, "Constraints", has what was left out and why).
# Clocks (de25/rtl/pll.sv): de25_pll_core_outclk0 clk_100, 1 clk_chipset, 2 the SDRAM chip's clock;
# de25_pll_vid_outclk0 clk_57_272 (also the output registers'), 1 clk_28_636, 2 clk_25_2.
# SYSTEM.sdc's max_delay bounds sit under its own clock-level false paths, which win over them. They are data delays
# here: those hold beside a false path.

proc pcxt_clk {p} {
	set c [get_clocks -nowarn $p]
	if {[get_collection_size $c] != 1} {
		post_message -type critical_warning "PCXT-EGA_DE25.sdc: [get_collection_size $c] clocks match $p, 1 expected"
	}
	return $c
}
proc pcxt_regs {pat} {
	set all {}
	foreach p $pat {
		set r [get_registers -nowarn $p]
		if {[get_collection_size $r] == 0} {
			post_message -type critical_warning "PCXT-EGA_DE25.sdc: no register $p: its constraint is not applied"
		} elseif {$all eq {}} { set all $r } else { set all [add_to_collection $all $r] }
	}
	return $all
}
proc pcxt_bound {from to ns} {
	set f [pcxt_regs $from]
	set t [pcxt_regs $to]
	if {$f ne {} && $t ne {}} { set_data_delay -from $f -to $t $ns }
}
proc pcxt_cut_to {pat} {
	set r [pcxt_regs $pat]
	if {$r ne {}} { set_false_path -to $r }
}

# The machine's clocks against the video clocks: 50 MHz multiples against 315/11 MHz. Every crossing has a
# synchroniser, or a toggle that says when a still word may be read.
foreach a {0 1} {
	set ca [pcxt_clk "*|emu|pll|pll_core|de25_pll_core_outclk$a"]
	foreach n {0 1 2} {
		set cb [pcxt_clk "*|emu|pll|pll_vid|de25_pll_vid_outclk$n"]
		if {[get_collection_size $ca] > 0 && [get_collection_size $cb] > 0} {
			set_false_path -from $ca -to $cb
			set_false_path -from $cb -to $ca
		}
	}
}

# rtl/video/vga_video_clock_mux.v: the card runs on clk_28_636 or on clk_25_2, never on both
set pcxt_out [pcxt_clk {*|emu|pll|pll_vid|de25_pll_vid_outclk0}]
set pcxt_leg [pcxt_clk {*|emu|pll|pll_vid|de25_pll_vid_outclk1}]
set pcxt_nat [pcxt_clk {*|emu|pll|pll_vid|de25_pll_vid_outclk2}]
if {[get_collection_size $pcxt_leg] > 0 && [get_collection_size $pcxt_nat] > 0} {
	set_clock_groups -logically_exclusive -group $pcxt_leg -group $pcxt_nat
}
# The pixel toggle passes one flop at 57 MHz and the colour is taken a clock later: one 57 MHz period, as on the DE10
if {[get_collection_size $pcxt_out] > 0 && [get_collection_size $pcxt_nat] > 0} {
	set_max_delay -from $pcxt_nat -to $pcxt_out 17.500
}
# The selector takes its select into each clock's own domain
set pcxt_src [pcxt_regs {*|emu|u_CHIPSET|* *|emu|hps_io|*}]
set pcxt_sel [get_registers -nowarn {*|emu|vga_video_clock_select|video_clock_control|*}]
if {$pcxt_src ne {} && [get_collection_size $pcxt_sel] > 0} { set_false_path -from $pcxt_src -to $pcxt_sel }

# First flops of the synchronisers, and flops set by an asynchronous reset and released on their own clock
pcxt_cut_to {*|emu|pll|lk_vid_s[0] *|emu|pll|lk_core_s[0]
	*|emu|video_retime_reset_sync[*]
	*|u_PERIPHERALS|video_reset_clock_sync[*] *|u_PERIPHERALS|video_reset_video_sync[*]
	*|emu|scale_video_ff[*] *|emu|screen_mode_video_ff[*] *|emu|arx_r[*] *|emu|ary_r[*]
	*|emu|video_credits_show_buf}

# The bus towards the video card, and the card's answer
foreach {s d} {video_address[*] video_io_address_sync1[*] video_data[*] video_io_data_sync1[*]
	video_io_write_n video_io_write_n_sync1 video_io_read_n video_io_read_n_sync1
	video_address_enable_n video_address_enable_n_sync1} {
	pcxt_bound "*|u_PERIPHERALS|u_ega_io_stretch|$s" "*|u_PERIPHERALS|$d" 10.0
}
pcxt_bound {*|u_PERIPHERALS|*} {*|u_PERIPHERALS|EGA_IO_DOUT_SYNC1[*] *|u_PERIPHERALS|EGA_IO_OE_SYNC1} 10.0
# DE25 only: the card's settings and the toggle that says they changed, less than one chipset clock apart
pcxt_bound {*|u_PERIPHERALS|*} {*|u_PERIPHERALS|ega_vram_frontend|*_sync1*} 10.0

# DE25 only: de25/rtl/vram_read_cross.sv, the video memories' read crossing (its contract; de25/NOTES.md, "Video memory")
foreach x {*|ega_vram_frontend|u_ega_vram|crt_cross *|vga_a000_cpu_frontend_inst|framebuffer|raster_cross} {
	pcxt_bound "$x|turn" "$x|turn_s\[0\]" 5.0
	pcxt_bound [list "$x|slot0\[*\]" "$x|slot1\[*\]"] "$x|ram_addr\[*\]" 10.0
	pcxt_bound [list "$x|hold0\[*\]" "$x|hold1\[*\]"] {*|u_PERIPHERALS|*} 12.0
}
