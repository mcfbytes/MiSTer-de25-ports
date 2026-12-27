# SPDX-License-Identifier: GPL-3.0-or-later
# SYSTEM.sdc for the DE25-Nano, read after the shell's. de25/NOTES.md, "Constraints and files", has what each clock is, what was
# left out, and why upstream's max_delay bounds are data delays here.

proc tandy_clk {p} {
	set c [get_clocks -nowarn $p]
	if {[get_collection_size $c] != 1} {
		post_message -type critical_warning "Tandy1000_DE25.sdc: [get_collection_size $c] clocks match $p, 1 expected"
	}
	return $c
}
proc tandy_regs {pat} {
	set all {}
	foreach p $pat {
		set r [get_registers -nowarn $p]
		if {[get_collection_size $r] == 0} {
			post_message -type critical_warning "Tandy1000_DE25.sdc: no register $p: its constraint is not applied"
		} elseif {$all eq {}} { set all $r } else { set all [add_to_collection $all $r] }
	}
	return $all
}
proc tandy_bound {from to} {
	set f [tandy_regs $from]
	set t [tandy_regs $to]
	if {$f ne {} && $t ne {}} { set_data_delay -from $f -to $t 10.0 }
}
proc tandy_cut_to {pat} {
	set r [tandy_regs $pat]
	if {$r ne {}} { set_false_path -to $r }
}

# The machine's clocks and the video clocks: 50 MHz multiples against 315/11 MHz, as upstream. 100 to 50 MHz and
# 28.6 to 57.3 MHz stay timed.
foreach m {0 1 2} {
	set ca [tandy_clk "*|emu|pll|pll_core|de25_pll_core_outclk$m"]
	foreach n {0 1} {
		set cb [tandy_clk "*|emu|pll|pll_vid|de25_pll_vid_outclk$n"]
		if {[get_collection_size $ca] > 0 && [get_collection_size $cb] > 0} {
			set_false_path -from $ca -to $cb
			set_false_path -from $cb -to $ca
		}
	}
}

# The PLLs' lock outputs belong to no clock
tandy_cut_to {*|emu|pll|lk_core_s[0] *|emu|pll|lk_vid_s[0]}

# The bus towards the video card, and the card's answers
foreach {s d} {video_io_address[*] io_address_1[*] video_io_data[*] io_data_1[*] video_io_write_n io_write_n_1
	video_io_read_n io_read_n_1 video_address_enable_n address_enable_n_1} {
	tandy_bound "*|u_PERIPHERALS|$s" "*|u_PERIPHERALS|cga_$d"
}
tandy_bound {*|u_PERIPHERALS|*} {*|u_PERIPHERALS|CGA_CRTC_DOUT_1[*] *|u_PERIPHERALS|CGA_CRTC_OE_1}
