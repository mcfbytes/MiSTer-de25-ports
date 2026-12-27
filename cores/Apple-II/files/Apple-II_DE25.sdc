# SPDX-License-Identifier: GPL-3.0-or-later
# The Apple-II core's constraints on the DE25-Nano: Apple-II.sdc with this board's clock names, then the serial card's
# clocks, which upstream leaves undeclared. Read after de25/de25_lw.sdc (de25/files_de25.qip; de25/NOTES.md, "SDC").

# 1. Apple-II.sdc. gamma_corr takes the core's pixel on ce_pix's rising edge only, and Apple-II.sv puts that edge on the
#    CLK_VIDEO edge where clk_sys has its own: a colour launched by clk_sys has four CLK_VIDEO clocks.
set apple2_pixel_clock [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
set apple2_gamma_capture_regs [get_registers -nowarn {
	*|emu|video_mixer|gamma|R_in*
	*|emu|video_mixer|gamma|G_in*
	*|emu|video_mixer|gamma|B_in*
	*|emu|video_mixer|gamma|hs
	*|emu|video_mixer|gamma|vs
	*|emu|video_mixer|gamma|hb
	*|emu|video_mixer|gamma|vb
	*|emu|video_mixer|gamma|gamma_index*
	*|emu|video_mixer|gamma|gamma_curve_rtl_0|*portb_address_reg*
}]
if {[get_collection_size $apple2_pixel_clock] == 1 && [get_collection_size $apple2_gamma_capture_regs] > 0} {
	set_multicycle_path -from $apple2_pixel_clock -to $apple2_gamma_capture_regs -setup 4
	set_multicycle_path -from $apple2_pixel_clock -to $apple2_gamma_capture_regs -hold 3
} else {
	post_message -type critical_warning "Apple-II_DE25.sdc: [get_collection_size $apple2_pixel_clock] pixel clocks and\
		[get_collection_size $apple2_gamma_capture_regs] gamma capture registers: the picture's paths have no multicycle"
}

# 2. The Super Serial Card's 6551 runs on two clocks made in logic: CLK_50M / 27 (high for 11 of the 27), and half of a third
#    of that at 19200 baud, the fastest. Every path between them, clk_sys and CLK_50M crosses domains, as upstream has it.
foreach {a2_name a2_reg a2_period a2_high} {
	a2_6551_xtal  *|emu|apple2_top|ssc|CLK_6551[4]       540.000  220.000
	a2_6551_baud  *|emu|apple2_top|ssc|COM2|TX_CLK_REG  3240.000 1620.000
} {
	set a2_node [get_registers -nowarn $a2_reg]
	if {[get_collection_size $a2_node] == 1} {
		create_clock -name $a2_name -period $a2_period -waveform [list 0.000 $a2_high] $a2_node
		set_clock_groups -asynchronous -group [get_clocks $a2_name]
	} else {
		post_message -type critical_warning "Apple-II_DE25.sdc: [get_collection_size $a2_node] registers match $a2_reg: no clock $a2_name"
	}
}
