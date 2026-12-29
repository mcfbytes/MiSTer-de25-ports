# SPDX-License-Identifier: GPL-3.0-or-later
# de25_pll_core: outclk0 clk_sys, outclk1 CLK_VIDEO, outclk2 SDRAM_CLK, all from one VCO. clk_sys and CLK_VIDEO cross
# without synchronisers, as on the DE10: never cut them apart. GBA.sdc only derives the PLL clocks, as the IOPLL's does.
if {[get_collection_size [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]] != 3} {
	post_message -type critical_warning "GBA_DE25.sdc: not three clocks *|emu|pll|pll_core|de25_pll_core_outclk*"
}

# the PLL's locked output, two flops into clk_sys (GBA.sv: sdram_init_sr): the first flop samples an asynchronous signal
set_false_path -to [get_registers -nowarn {*|emu|sdram_init_sr[0]}]
