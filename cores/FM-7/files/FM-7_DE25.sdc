# SPDX-License-Identifier: GPL-3.0-or-later
# FM-7 on the DE25-Nano, read after the shell's constraints: the core PLL's locked goes through two flops into the
# machine's clock. The first samples an asynchronous signal, so its path is not timed.
foreach r {*|emu|lock_s[0] *|emu|u_sdram|init_s[0]} {
	set k [get_registers -nowarn $r]
	if {[get_collection_size $k] == 0} {
		post_message -type critical_warning "FM-7_DE25.sdc: no register $r: its false path is not applied"
	} else { set_false_path -to $k }
}
