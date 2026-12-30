# SPDX-License-Identifier: GPL-3.0-or-later
# I, Robot's own constraints on the DE25-Nano, read after the shell's: Arcade-I-Robot.sdc's with this board's names (de25/NOTES.md, "Clocks").
# E and Q are no clocks here, so their two generated clocks are gone.
set irobot_20 [get_clocks -nowarn {*|emu|pll_i|pll_core|de25_pll_core_outclk*}]
set irobot_12 [get_clocks -nowarn {*|emu|cpu_pll_i|pll_vid|de25_pll_vid_outclk*}]
if {[get_collection_size $irobot_20] == 0 || [get_collection_size $irobot_12] == 0} {
	post_message -type critical_warning "irobot_DE25.sdc: a core clock was not found: the video and the CPU board's clocks are timed against each other"
} else {
	# two oscillators on the arcade board: every crossing is a synchroniser, a held payload or a dual-clock RAM
	set_clock_groups -asynchronous -group $irobot_20 -group $irobot_12
}
# the PLLs' locks: the first flip-flop samples an asynchronous signal
foreach irobot_n {lock_s cpu_lock_s} {
	set irobot_r [get_registers -nowarn "*|emu|${irobot_n}\[0\]"]
	if {[get_collection_size $irobot_r] == 0} {
		post_message -type critical_warning "irobot_DE25.sdc: no register emu|${irobot_n}\[0\]: its false path is not applied"
	} else {
		set_false_path -to $irobot_r
	}
}
# the download queue's Gray pointers: bits of one step may not arrive more than a clock apart
foreach {irobot_s irobot_d} {ld_wr_gray ld_wr_gray_s1 ld_rd_gray ld_rd_gray_s1} {
	set irobot_a [get_registers -nowarn "*|emu|core_i|${irobot_s}\[*\]"]
	set irobot_b [get_registers -nowarn "*|emu|core_i|${irobot_d}\[*\]"]
	if {[get_collection_size $irobot_a] == 0 || [get_collection_size $irobot_b] == 0} {
		post_message -type critical_warning "irobot_DE25.sdc: the Gray pointer $irobot_s was not found: its skew is unbounded"
	} else {
		set_max_skew -from $irobot_a -to $irobot_b 20.0
	}
}
