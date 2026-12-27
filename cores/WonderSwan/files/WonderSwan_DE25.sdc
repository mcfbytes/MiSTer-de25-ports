# SPDX-License-Identifier: GPL-3.0-or-later
# The WonderSwan core's own constraints on the DE25-Nano, read after the shell's. WonderSwan.sdc has none of its own.
# de25_pll_core's outclk0 clk_sys, outclk1 clk_ram (3x) and outclk2 (SDRAM_CLK only) come from one VCO. Requests, data
# and saves cross between clk_sys and clk_ram with no synchroniser: never cut the two apart.
if {[get_collection_size [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]] != 3} {
	post_message -type critical_warning "WonderSwan_DE25.sdc: not three clocks *|emu|pll|pll_core|de25_pll_core_outclk*"
}

# the PLL's locked output, two flops into clk_ram (WonderSwan.sv: sdram_init_sr): the first samples an asynchronous signal
set_false_path -to [get_registers -nowarn {*|emu|sdram_init_sr[0]}]
