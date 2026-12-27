# SPDX-License-Identifier: GPL-3.0-or-later
# The TSConf core's own constraints on the DE25-Nano (TSConf.sdc's, for this board's clocks), read after the shell's.
# de25_pll_core: outclk0 clk_sys 84 MHz, outclk1 CLK_VIDEO 56 MHz, outclk2 fclk 28 MHz, outclk3 SDRAM_CLK only. One VCO, so
# the analyser times every crossing between them. What became of each of upstream's lines: de25/NOTES.md, "Timing constraints".
proc ts_rule {what from to setup} {
	if {[get_collection_size $from] == 0 || [get_collection_size $to] == 0} {
		post_message -type critical_warning "TSConf_DE25.sdc: $what: [get_collection_size $from] sources, [get_collection_size $to] ends: the constraint is not applied"
	} else {
		set_multicycle_path -end -from $from -to $to -setup $setup
		set_multicycle_path -end -from $from -to $to -hold [expr {$setup - 1}]
	}
}
set ts_sys  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
set ts_vid  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
set ts_fclk [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk2}]

# only the menu's options, the gamma settings and the forced scan doubler go from clk_sys to CLK_VIDEO
ts_rule "clk_sys to CLK_VIDEO" $ts_sys $ts_vid 2

# The machine's request to the SDRAM controller is taken three clk_sys after the fclk edge that made it, at `cyc`. Only
# from fclk's registers: the arbiter's loader registers are on clk_sys and may change one clock before.
ts_rule "fclk to the SDRAM controller" $ts_fclk [get_registers -nowarn {*|emu|tsconf|sdram|*}] 3

# General Sound's Z80 proper moves on one clk_sys in three; T80pa's own registers, outside u0, also on the clock after
set ts_gscpu [get_registers -nowarn {*|emu|tsconf|gs_top|gs|CPU|u0|*}]
ts_rule "the General Sound Z80" $ts_gscpu $ts_gscpu 2

# the PLL's locked output is asynchronous: the first of two flops in the SDRAM controller samples it
set ts_init [get_registers -nowarn {*|emu|tsconf|sdram|init_s[0]}]
if {[get_collection_size $ts_init] > 0} {
	set_false_path -to $ts_init
} else {
	post_message -type critical_warning "TSConf_DE25.sdc: no register *|emu|tsconf|sdram|init_s\[0\]: the PLL's locked is timed as data"
}

# the machine's reset is asserted asynchronously and released through rst_sync's two flops: only their clear pins are cut
set ts_rst [get_pins -nowarn -compatibility_mode {*|emu|tsconf|myrst|rst_sync[*]|clrn}]
if {[get_collection_size $ts_rst] > 0} {
	set_false_path -to $ts_rst
} else {
	post_message -type critical_warning "TSConf_DE25.sdc: no clear pin of *|emu|tsconf|myrst|rst_sync: the reset's release is timed"
}
