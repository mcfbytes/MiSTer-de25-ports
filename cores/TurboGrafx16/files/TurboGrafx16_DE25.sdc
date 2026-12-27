# SPDX-License-Identifier: GPL-3.0-or-later
# TurboGrafx16.sdc for the DE25-Nano (de25/NOTES.md, "SDC"). Its two-clock exception on the SDRAM controller is not
# ported: dout and rd_rdy change one clk_ram before clk_sys samples them. Every SDRAM path is a one-clock path here.

proc tgfx_regs {pat what} {
	set r [get_registers -nowarn $pat]
	if {[get_collection_size $r] == 0} {
		post_message -type critical_warning "TurboGrafx16_DE25.sdc: no register $pat ($what): its constraint is not applied"
	}
	return $r
}

# the audio filters step every 16 clk_sys or more, as in TurboGrafx16.sdc
foreach f {psg_filter adpcm_filter} {
	set r [tgfx_regs "*|emu|$f|*" $f]
	if {[get_collection_size $r] > 0} {
		set_multicycle_path -from $r -setup 3
		set_multicycle_path -from $r -hold 2
	}
}

# the PLL's locked output, two flops into clk_ram: the first flop samples an asynchronous signal
set_false_path -to [tgfx_regs {*|emu|sdram_lock[0]} "SDRAM init synchroniser"]
