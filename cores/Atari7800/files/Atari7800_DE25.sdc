# SPDX-License-Identifier: GPL-3.0-or-later
# The Atari 7800 core's constraints on the DE25-Nano: Atari7800.sdc's and rtl/arm7tdmi/arm7tdmi.sdc's with this board's
# clock names, read after the shell's. Two clock families reach the core through the region selectors (de25/rtl/pll.sv):
#   NTSC  *|emu|pll|pll_core|de25_pll_core_outclk<n>    PAL  *|emu|pll|pll_vid|de25_pll_vid_outclk<n>
#   n = 0 clk_sys (1x), 1 clk_vid (4x), 2 clk_arm (5x), 3 the SDRAM chip's clock (4x, at its phase)
# Each family is one VCO; the two never run at once. The reasons are in de25/NOTES.md, "Timing constraints".

proc a78_clk {fam n} {
	if {$fam eq "ntsc"} { set p "*|emu|pll|pll_core|de25_pll_core_outclk$n" } else { set p "*|emu|pll|pll_vid|de25_pll_vid_outclk$n" }
	set c [get_clocks -nowarn $p]
	if {[get_collection_size $c] != 1} {
		post_message -type critical_warning "Atari7800_DE25.sdc: [get_collection_size $c] clocks match $p, 1 expected"
	}
	return $c
}
proc a78_regs {pat what} {
	set r [get_registers -nowarn $pat]
	if {[get_collection_size $r] == 0} {
		post_message -type critical_warning "Atari7800_DE25.sdc: no register $pat ($what): its constraint is not applied"
	}
	return $r
}
proc a78_some {args} {
	foreach c $args { if {[get_collection_size $c] == 0} { return 0 } }
	return 1
}

set a78_ntsc [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]
set a78_pal  [get_clocks -nowarn {*|emu|pll|pll_vid|de25_pll_vid_outclk*}]
if {[a78_some $a78_ntsc $a78_pal]} {
	set_clock_groups -logically_exclusive -group $a78_ntsc -group $a78_pal
}

set a78_sdram [a78_regs {*|emu|sdram|*} "the SDRAM controller"]
set a78_word  [a78_regs {*|emu|sdram|last_data[*] *|emu|sdram|fresh} "the SDRAM word's second half"]
set a78_lnw   [a78_regs {*|emu|sdram|ln_w0[*] *|emu|sdram|ln_w1[*]} "the ARM's words from the SDRAM"]
set a78_lna   [a78_regs {*|rom_store|ln_addr[*] *|rom_store|ln_ord[*]} "the ARM's line request"]
set a78_xsin  [a78_regs {*|xs_addr[*] *|xs_wren* *|xs_wdata[*]} "the one-clock RAMs' clk_sys side, in"]
set a78_xsout [a78_regs {*|xs_q[*]} "the one-clock RAMs' clk_sys side, out"]

# arm7tdmi.sdc: the cartridge selection reaches clk_arm whenever it likes, and nothing there reads it in a known cycle
set a78_config [a78_regs {*|emu|hps_io|status[*]} "the OSD's options"]
foreach a78_p {*|emu|use_tape* *|emu|detect2600|force_bs[*] *|emu|cart_is_7800* *|emu|cart_extent|*} {
	set a78_config [add_to_collection $a78_config [a78_regs $a78_p "the cartridge selection"]]
}

foreach fam {ntsc pal} {
	set sys [a78_clk $fam 0]
	set arm [a78_clk $fam 2]
	if {![a78_some $sys $arm]} { continue }

	# Atari7800.sdc: the byte read is taken 5 clk_vid periods after its capture
	if {[a78_some $a78_sdram]} {
		set_multicycle_path -setup 2 -from $a78_sdram -to $sys
		set_multicycle_path -hold  1 -from $a78_sdram -to $sys
	}
	if {[a78_some $a78_config]} { set_false_path -from $a78_config -to $arm }

	# the ARM's lines: a toggle crosses in the nearest edges (3.5 ns, register to register: ln_req, ln_tog); what goes with it
	# is read one clock of the other side later, and stands for longer than that
	if {[a78_some $a78_lnw]} {
		set_multicycle_path -end -setup 2 -from $a78_lnw -to $arm
		set_multicycle_path -end -hold  1 -from $a78_lnw -to $arm
	}
	if {[a78_some $a78_lna $a78_sdram]} {
		set_multicycle_path -end -setup 2 -from $a78_lna -to $a78_sdram
		set_multicycle_path -end -hold  1 -from $a78_lna -to $a78_sdram
	}

	# the RAMs' clk_sys requests are registered on the fourth clk_arm edge of the clk_sys period (de25/rtl/cart_ram_tdp_a5.sv)
	if {[a78_some $a78_xsin]} {
		set_multicycle_path -end -setup 4 -from $sys -to $a78_xsin
		set_multicycle_path -end -hold  3 -from $sys -to $a78_xsin
	}
	# their answers are registered on the first, four clk_arm periods before clk_sys takes them
	if {[a78_some $a78_xsout]} {
		set_multicycle_path -start -setup 4 -from $a78_xsout -to $sys
		set_multicycle_path -start -hold  3 -from $a78_xsout -to $sys
	}
}

# an answer that makes the next request (a stream pointer into the cartridge RAM): first edge to fourth
if {[a78_some $a78_xsin $a78_xsout]} {
	set_multicycle_path -setup 3 -from $a78_xsout -to $a78_xsin
	set_multicycle_path -hold  2 -from $a78_xsout -to $a78_xsin
}

# the word's hand-over from the pins' register to last_data is one clk_vid after the capture: 4 periods are left to
# clk_sys, 55 ns to the RAMs' request registers. The figures are the shorter family's.
if {[a78_some $a78_word]} { set_max_delay -from $a78_word -to [a78_clk ntsc 0] 69.8 }
if {[a78_some $a78_word]} { set_max_delay -from $a78_word -to [a78_clk pal 0]  69.8 }
if {[a78_some $a78_sdram $a78_xsin]} { set_max_delay -from $a78_sdram -to $a78_xsin 55.0 }

# DE25 only: levels taken into another clock by two flops. The first flop of each samples an asynchronous signal.
foreach a78_p {*|emu|pll|ts0[*] *|emu|pll|s_ntsc[0] *|emu|pll|s_pal[0] *|emu|pll|s_quiet[0] *|emu|pll|s_want[0]
	*|emu|pll_busy_s[0] *|emu|pll_busy_v[0] *|emu|arm_reset_s[0] *|emu|sdram|init_s[0]} {
	set a78_r [a78_regs $a78_p "a synchroniser"]
	if {[a78_some $a78_r]} { set_false_path -to $a78_r }
}
