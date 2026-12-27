# SPDX-License-Identifier: GPL-3.0-or-later
# SYSTEM.sdc for the DE25-Nano, read after the shell's (de25/NOTES.md, "Constraints", has what was left out and why).
# Clocks (de25/rtl/pll.sv): de25_pll_vid_outclk0 clk_100, 1 clk_chipset; de25_pll_core_outclk0 clk_28_636,
# 1 clk_57_272 (also the output registers'), 2 clk_114_544, 3 the SDRAM chip's clock.
# SYSTEM.sdc's max_delay bounds sit under its own clock-level false paths, which win over them. They are data delays
# here: those hold beside a false path.

proc pcxt_clk {p} {
	set c [get_clocks -nowarn $p]
	if {[get_collection_size $c] != 1} {
		post_message -type critical_warning "PCXT_DE25.sdc: [get_collection_size $c] clocks match $p, 1 expected"
	}
	return $c
}
proc pcxt_regs {pat} {
	set all {}
	foreach p $pat {
		set r [get_registers -nowarn $p]
		if {[get_collection_size $r] == 0} {
			post_message -type critical_warning "PCXT_DE25.sdc: no register $p: its constraint is not applied"
		} elseif {$all eq {}} { set all $r } else { set all [add_to_collection $all $r] }
	}
	return $all
}
proc pcxt_bound {from to} {
	set f [pcxt_regs $from]
	set t [pcxt_regs $to]
	if {$f ne {} && $t ne {}} { set_data_delay -from $f -to $t 10.0 }
}
proc pcxt_cut_to {pat} {
	set r [pcxt_regs $pat]
	if {$r ne {}} { set_false_path -to $r }
}

# The machine's clocks and the video and SDRAM clocks: 50 MHz multiples against 315/11 MHz. Every crossing has a
# synchroniser or a toggle handshake in the core.
foreach a {*|emu|pll|pll_vid|de25_pll_vid_outclk0 *|emu|pll|pll_vid|de25_pll_vid_outclk1} {
	set ca [pcxt_clk $a]
	foreach n {0 1 2} {
		set cb [pcxt_clk "*|emu|pll|pll_core|de25_pll_core_outclk$n"]
		if {[get_collection_size $ca] > 0 && [get_collection_size $cb] > 0} {
			set_false_path -from $ca -to $cb
			set_false_path -from $cb -to $ca
		}
	}
}

# Latched on the falling chipset edge while reset is asserted and the CPU held; constant while the machine runs
set pcxt_model [pcxt_regs {*|emu|tandy_applied_r* *|emu|pcjr_applied_r* *|emu|pcjr_ram_size_r[*] *|emu|hgc_mode* *|emu|ega_active_r*}]
if {$pcxt_model ne {}} { set_false_path -from $pcxt_model }

# First flops of the synchronisers, and flops set by an asynchronous reset and released on their own clock
pcxt_cut_to {*|emu|pll|lk_vid_s[0] *|emu|pll|lk_core_s[0]
	*|emu|video_retime_reset_sync[*] *|emu|video_retime_57_sync[*]
	*|emu|ega_active_vid_sync[0] *|emu|crt480i_out_meta
	*|emu|scale_video_meta[*] *|emu|screen_mode_video_meta[*] *|emu|border_video_meta
	*|emu|scale_cga_meta[*] *|emu|screen_mode_cga_meta[*] *|emu|ar_video_out_meta[*]
	*|emu|swap_video_out_meta *|emu|border_video_out_meta *|emu|scale_video_out_meta[*]
	*|u_PERIPHERALS|video_reset_cga_sync[*] *|u_PERIPHERALS|video_reset_hgc_sync[*]
	*|u_PERIPHERALS|*video_reset_clock_sync[*]
	*|u_PERIPHERALS|ega_active_cga_sync[0] *|u_PERIPHERALS|ega_active_hgc_sync[0]
	*|u_PERIPHERALS|tandy_video_cga_sync[0]}

# The bus towards the video cards, and the cards' answers
foreach {s d} {video_io_address[*] io_address_1[*] video_io_data[*] io_data_1[*] video_io_write_n io_write_n_1 video_io_read_n io_read_n_1} {
	pcxt_bound "*|u_PERIPHERALS|$s" "*|u_PERIPHERALS|cga_$d"
	pcxt_bound "*|u_PERIPHERALS|$s" "*|u_PERIPHERALS|hgc_$d"
}
pcxt_bound {*|u_PERIPHERALS|video_address_enable_n} {*|u_PERIPHERALS|cga_address_enable_n_1 *|u_PERIPHERALS|hgc_address_enable_n_1}
pcxt_bound {*|u_PERIPHERALS|*} {*|u_PERIPHERALS|CGA_CRTC_DOUT_1[*] *|u_PERIPHERALS|CGA_CRTC_OE_1
	*|u_PERIPHERALS|HGC_CRTC_DOUT_1[*] *|u_PERIPHERALS|HGC_CRTC_OE_1}
pcxt_bound {*|u_PERIPHERALS|hgc1|hgc_control_reg[7]} {*|u_PERIPHERALS|hgc_page_meta[0]}
pcxt_bound {*|u_PERIPHERALS|*} {*|u_PERIPHERALS|*ega_io_address_sync1[*] *|u_PERIPHERALS|*ega_io_data_sync1[*]
	*|u_PERIPHERALS|*ega_io_write_n_sync1 *|u_PERIPHERALS|*ega_io_read_n_sync1 *|u_PERIPHERALS|*ega_address_enable_n_sync1
	*|u_PERIPHERALS|*EGA_IO_DOUT_SYNC1[*] *|u_PERIPHERALS|*EGA_IO_OE_SYNC1}

# DE25 only: the words sdram_xbridge holds while its toggle crosses two flops
pcxt_bound {*|emu|u_cpu_bridge|s_addr[*] *|emu|u_cpu_bridge|s_wdata[*] *|emu|u_cpu_bridge|s_wbe[*] *|emu|u_cpu_bridge|s_len[*]
	*|emu|u_cpu_bridge|s_we *|emu|u_ldr_bridge|s_addr[*] *|emu|u_ldr_bridge|s_wdata[*]} {*|emu|*}
pcxt_bound {*|emu|u_cpu_bridge|rbuf[*]} {*|emu|u_CHIPSET|*}
