# SPDX-License-Identifier: GPL-3.0-or-later
# The MacLC core's own constraints on the DE25-Nano, read after the shell's (MacLC.sdc with this board's names; what was
# left out, and why: de25/NOTES.md, "Constraints").
# de25_pll_core's outclk0 clk_mem, outclk1 clk_sys (half of it) and outclk2 (SDRAM_CLK only) come from one VCO.
# The SDRAM controller and the CPU share data with no synchroniser: never cut the two apart, and no multicycle there.
set mlc_core [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]
set mlc_vga  [get_clocks -nowarn {*|emu|pllv|pll_vid|de25_pll_vid_outclk*}]
set mlc_rgb  [get_clocks -nowarn {*|emu|pllv|pll_vid_alt|de25_pll_vid_alt_outclk*}]
# clk_vid is one of two more IOPLLs' clocks through a selector (de25/rtl/pll_video.sv), asynchronous to the core's as in
# MacLC.sdc. Only one of the two reaches the core at a time: no path is timed from one to the other.
if {[get_collection_size $mlc_core] != 3 || [get_collection_size $mlc_vga] == 0 || [get_collection_size $mlc_rgb] == 0} {
	post_message -type critical_warning "MacLC_DE25.sdc: not three clocks *|emu|pll|pll_core|de25_pll_core_outclk*, or no *|emu|pllv|pll_vid|de25_pll_vid_outclk* or *|emu|pllv|pll_vid_alt|de25_pll_vid_alt_outclk*: clk_vid's crossings are timed as synchronous"
} else {
	set_clock_groups -asynchronous -group $mlc_core -group [get_clocks {*|emu|pllv|pll_vid*|de25_pll_vid*_outclk*}]
	set_clock_groups -logically_exclusive -group $mlc_vga -group $mlc_rgb
}

# mlc_mc TO ?FROM?: two clocks for the paths to TO (from FROM only); a pattern that names nothing is reported
proc mlc_mc {to {from ""}} {
	set t [get_keepers -nowarn $to]
	if {[get_collection_size $t] == 0} {
		post_message -type critical_warning "MacLC_DE25.sdc: no keeper $to: its multicycle is not applied"
		return
	}
	if {$from eq ""} {
		set_multicycle_path -setup -end 2 -to $t
		set_multicycle_path -hold  -end 1 -to $t
		return
	}
	set f [get_keepers -nowarn $from]
	if {[get_collection_size $f] == 0} {
		post_message -type critical_warning "MacLC_DE25.sdc: no keeper $from: its multicycle is not applied"
		return
	}
	set_multicycle_path -setup -end 2 -from $f -to $t
	set_multicycle_path -hold  -end 1 -from $f -to $t
}

# MacLC.sdc: the kernel's registers move only with tg68_clkena, two clk_sys apart or more
mlc_mc {*|emu|tg68k|tg68k|*} {*|emu|tg68k|tg68k|*}
# MacLC.sdc: the peripherals' read data, five clk_sys or more after the address
mlc_mc {*|emu|periph_din_reg[*]}

# mlc_fp TO: no timing to TO, a synchroniser's first flop; a pattern that names nothing is reported
proc mlc_fp {to} {
	set t [get_registers -nowarn $to]
	if {[get_collection_size $t] == 0} {
		post_message -type critical_warning "MacLC_DE25.sdc: no register $to: its false path is not applied"
		return
	}
	set_false_path -to $t
}
# MacLC.sdc's: the scan-out's settings, its reset, and the blanks back to clk_sys
foreach r {vmode_meta* monid_meta* vidrst_meta* vbl_meta* hbl_meta*} { mlc_fp "*|emu|*$r" }
# MacLC.sdc's tbyp_meta* and tsel_meta* are left out: MacLC.sv ties their inputs to 0, so there is no path to cut
# this board's: the PLL's lock into clk_sys (MacLC.sv) and with the re-init pulse into clk_mem (sdram.v), the monitor's rate into CLK_50M
mlc_fp {*|emu|sdram|init_s[0]}
mlc_fp {*|emu|pix_alt_s1}
mlc_fp {*|emu|pll_locked_sync[0]}
