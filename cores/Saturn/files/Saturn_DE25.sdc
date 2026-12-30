# SPDX-License-Identifier: GPL-3.0-or-later
# The Saturn core's own constraints (Saturn.sdc and rtl/FX68K/fx68k.sdc ported), read after the shell's. Four clock
# families reach the core through de25/rtl/pll.sv, one at a time (de25/NOTES.md, "Clocks")

set sat_groups {}
foreach sat_p {pll_core pll_vid pll_vid_alt pll_vid_alt2} {
	set sat_c [get_clocks -nowarn "*|emu|pll|${sat_p}|de25_${sat_p}_outclk*"]
	if {[get_collection_size $sat_c] == 0} {
		post_message -type critical_warning "Saturn_DE25.sdc: no clock *|emu|pll|${sat_p}|de25_${sat_p}_outclk*: the four rates are timed against each other"
	} else {
		lappend sat_groups -group $sat_c
	}
}
if {[llength $sat_groups] > 2} { set_clock_groups -logically_exclusive {*}$sat_groups }

proc sat_keep {pat what} {
	set k [get_keepers -nowarn $pat]
	if {[get_collection_size $k] == 0} {
		post_message -type critical_warning "Saturn_DE25.sdc: no keeper $pat ($what): its constraint is not applied"
	}
	return $k
}
proc sat_from {pat what} {
	set k [sat_keep $pat $what]
	if {[get_collection_size $k] > 0} { set_false_path -from $k }
}
proc sat_to {pat what} {
	set k [sat_keep $pat $what]
	if {[get_collection_size $k] > 0} { set_false_path -to $k }
}

# Saturn.sdc's settings that stand still while the machine runs. Its false paths from ioctl_*, sd_* and img_* are not
# carried: they cut strobes of one clock, and that clock's 17 ns are met without them. Nor is its multicycle into ascal.
sat_from {*|emu|hps_io|status[*]} "the menu's settings"
# The core reads pads 0 and 1 only: Quartus removes joystick_2 to _4, which nothing loads.
# Native trigger updates must meet timing into the 3D-pad poll snapshots: joystick_lt/rt_analog are not listed.
foreach sat_j {joystick_0 joystick_1 joystick_l_analog_0 joystick_l_analog_1 joystick_r_analog_0 joystick_r_analog_1} {
	sat_from "*|emu|hps_io|${sat_j}\[*\]" "the pads"
}
sat_from {*|emu|hps_io|RTC[*]} "the clock's setting"
sat_from {*|emu|cart_auto[*]} "the cartridge chosen for the disc"
foreach sat_r {game_id cd_area_symbol dezaemon2_hack} {
	set sat_k [get_registers -nowarn "*|emu|${sat_r}*"]
	if {[get_collection_size $sat_k] > 0} { set_false_path -from $sat_k }
}
foreach sat_r {en216p voff crop_size} {
	set sat_k [get_registers -nowarn "*|emu|${sat_r}*"]
	if {[get_collection_size $sat_k] > 0} { set_false_path -from $sat_k }
}

# rtl/FX68K/fx68k.sdc (its *fx68k:* entity prefix names nothing under Quartus Prime Pro; the instance is M68K)
proc sat_mc {from to what} {
	set f [sat_keep $from "$what, from"]
	set t [sat_keep $to "$what, to"]
	if {[get_collection_size $f] > 0 && [get_collection_size $t] > 0} {
		set_multicycle_path -start -setup -from $f -to $t 2
		set_multicycle_path -start -hold  -from $f -to $t 1
	}
}
sat_mc {*|M68K|Ir[*]} {*|M68K|microAddr[*]} "fx68k Ir to microAddr"
sat_mc {*|M68K|Ir[*]} {*|M68K|nanoAddr[*]} "fx68k Ir to nanoAddr"
sat_mc {*|nanoLatch[*]} {*|excUnit|alu|pswCcr[*]} "fx68k nanoLatch to pswCcr"
sat_mc {*|excUnit|alu|oper[*]} {*|excUnit|alu|pswCcr[*]} "fx68k ALU operand to pswCcr"

# The rate switch. Its state machine samples levels of other domains through two flops; its select moves only while no
# clock runs, and its enables reach each input's own first two flops. en_dot -> the clk_sys selector stays timed.
foreach sat_s {s_lk0[*] s_off_sys[0] s_off_ram[0] s_park[0] s_t1[0] s_t2[0] s_want0[*]} {
	sat_to "*|emu|pll|$sat_s" "the rate switch's synchronisers"
}
sat_from {*|emu|pll|sel[*]} "the select"
sat_from {*|emu|pll|en_ram} "the memory clocks' enable"
sat_from {*|emu|pll|en_sys} "the machine clock's enable"
foreach sat_q {sdram1|q_s[0] ddram|q_s[0]} { sat_to "*|emu|$sat_q" "the memories' quiesce" }
