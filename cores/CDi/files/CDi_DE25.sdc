# SPDX-License-Identifier: GPL-3.0-or-later
# CDi.sdc for the DE25-Nano (de25/NOTES.md, "SDC"): read after the shell's. The core's clocks are outputs of one IOPLL,
# de25_pll_core: outclk0 clk_sys 30 MHz, outclk1 clk_audio 6.615384, outclk2 clk_mpeg 86, outclk3 SDRAM_CLK.

proc cdi_clk {n what} {
	set c [get_clocks -nowarn "*|emu|pll|pll_core|de25_pll_core_outclk$n"]
	if {[get_collection_size $c] != 1} {
		post_message -type critical_warning "CDi_DE25.sdc: no single clock de25_pll_core_outclk$n ($what): its crossings are timed as synchronous"
	}
	return $c
}
set cdi_sys   [cdi_clk 0 clk_sys]
set cdi_audio [cdi_clk 1 clk_audio]
set cdi_mpeg  [cdi_clk 2 clk_mpeg]

# Every crossing between them is a synchroniser, or a value held behind one (CDi.sdc cuts them one by one, by names
# this tool changes). One VCO relates the clocks, so their closest edges are 0.4 ns apart, which no path meets. A
# bound instead of a cut: a held value arrives within one period of the faster clock, before the flag that announces it.
proc cdi_cross {a b ns} {
	if {[get_collection_size $a] == 0 || [get_collection_size $b] == 0} { return }
	foreach {f t} [list $a $b $b $a] {
		set_max_delay -from $f -to $t $ns
		set_false_path -hold -from $f -to $t
	}
}
cdi_cross $cdi_sys $cdi_mpeg  11.6
cdi_cross $cdi_sys $cdi_audio 33.3

# the PLL's locked output, two flops into clk_sys: the first flop samples an asynchronous signal
set cdi_lock [get_registers -nowarn {*|emu|sdram_lock[0]}]
if {[get_collection_size $cdi_lock] == 0} {
	post_message -type critical_warning "CDi_DE25.sdc: no register *|emu|sdram_lock\[0\]: the SDRAM init synchroniser is timed"
} else {
	set_false_path -to $cdi_lock
}
