# SPDX-License-Identifier: GPL-3.0-or-later
# The ColecoAdam core's own constraint on the DE25-Nano, read after the shell's (de25/files_de25.qip). The core has one
# clock, de25_pll_core's outclk0; outclk1 is SDRAM_CLK only. Upstream has no SDC, so nothing is ported from one.

# the PLL's locked output is asynchronous: the first of two flops on clk_sys in ColecoAdam.sv samples it
set col_init [get_registers -nowarn {*|emu|sdram_init[0]}]
if {[get_collection_size $col_init] > 0} {
	set_false_path -to $col_init
} else {
	post_message -type critical_warning "ColecoAdam_DE25.sdc: no register *|emu|sdram_init\[0\]: the PLL's locked is timed as data"
}
