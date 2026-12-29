# SPDX-License-Identifier: GPL-3.0-or-later
# The SGB core's constraints on the DE25-Nano (de25/NOTES.md, "Clocks" and "SDRAM"), read after the shell's. Two clock
# families reach the core through the region selectors of de25/rtl/pll.sv, never both at once:
#   PAL  de25_pll_core: outclk0 clk_mem, outclk1 clk_sys, outclk2 the SDRAM clock (cascade, de25/core_up)
#   NTSC de25_pll_vid:  outclk0 clk_mem, outclk1 clk_sys, outclk2 the SDRAM clock (de25/vid_mhz)
# CLK_VIDEO is the register vid_div on clk_mem, one generated clock per family.

proc sgb_clk {fam n what} {
	if {$fam eq "pal"} { set p "*|emu|pll|pll_core|de25_pll_core_outclk$n" } else { set p "*|emu|pll|pll_vid|de25_pll_vid_outclk$n" }
	set c [get_clocks -nowarn $p]
	if {[get_collection_size $c] != 1} {
		post_message -type critical_warning "SGB_DE25.sdc: [get_collection_size $c] clocks match $p ($what), 1 expected"
	}
	return $c
}
proc sgb_regs {pat what} {
	set r [get_registers -nowarn $pat]
	if {[get_collection_size $r] == 0} {
		post_message -type critical_warning "SGB_DE25.sdc: no register $pat ($what): its constraint is not applied"
	}
	return $r
}

foreach fam {pal ntsc} {
	set sgb_mem($fam) [sgb_clk $fam 0 "$fam clk_mem"]
	set sgb_sys($fam) [sgb_clk $fam 1 "$fam clk_sys"]
	set sgb_ph($fam)  [sgb_clk $fam 2 "$fam SDRAM clock"]
}

# CLK_VIDEO rises at clk_mem's 2nd and 4th edge of each clk_sys period (edges 3 and 7 counted from clk_sys's rise)
set sgb_vdiv [sgb_regs {*|emu|pll|vid_div} "CLK_VIDEO's divider"]
if {[get_collection_size $sgb_vdiv] == 1} {
	foreach fam {pal ntsc} {
		if {[get_collection_size $sgb_mem($fam)] != 1} { continue }
		create_generated_clock -name "sys_top|emu|pll|clk_vid_$fam" -source [get_pins -compatibility_mode {*|emu|pll|vid_div|clk}] \
			-master_clock $sgb_mem($fam) -edges {3 5 7} -add $sgb_vdiv
	}
}

if {[get_collection_size $sgb_mem(pal)] > 0 && [get_collection_size $sgb_mem(ntsc)] > 0} {
	set_clock_groups -logically_exclusive \
		-group [get_clocks {*|emu|pll|pll_core|de25_pll_core_outclk* *|emu|pll|clk_vid_pal}] \
		-group [get_clocks {*|emu|pll|pll_vid|de25_pll_vid_outclk* *|emu|pll|clk_vid_ntsc}]
}

# de25_lw.sdc made its clock groups before the two CLK_VIDEO clocks existed (de25.qip comes first), so they are cut
# here from the shell's clocks. Two groups only: neither CLK_VIDEO against its own clk_mem and clk_sys, nor the shell's own pairs, change.
set sgb_vid [get_clocks -nowarn {*|emu|pll|clk_vid_pal *|emu|pll|clk_vid_ntsc}]
set sgb_shell {}
foreach_in_collection c [get_clocks -nowarn *] {
	if {![is_clock_defined $c]} { continue }
	set n [get_clock_info -name $c]
	set pad 0
	foreach_in_collection t [get_clock_info -targets $c] {
		if {[get_node_info -name $t] eq {CLOCK2_50}} { set pad 1 }
	}
	if {$pad} { lappend sgb_shell $n; continue }
	foreach p {*|emu|* hps|u_emif_hps|* internal_clk} { if {[string match $p $n]} { set n {} } }
	foreach p {*pll_up* *pll_ddr* *pll_pix* hdmi_tx_clk clk_v16 *pll_audio* hps_internal_osc} {
		if {$n ne {} && [string match $p $n]} { lappend sgb_shell $n; break }
	}
}
foreach p {*pll_ddr* *pll_pix* hdmi_tx_clk *pll_audio*} {
	if {[lsearch -glob $sgb_shell $p] < 0} { post_message -type critical_warning "SGB_DE25.sdc: no shell clock $p to cut from CLK_VIDEO" }
}
if {[get_collection_size $sgb_vid] == 2 && [llength $sgb_shell] > 0} {
	set_clock_groups -asynchronous -group $sgb_vid -group [get_clocks $sgb_shell]
} else {
	post_message -type critical_warning "SGB_DE25.sdc: [get_collection_size $sgb_vid] CLK_VIDEO clocks (2 expected), [llength $sgb_shell] shell clocks: CLK_VIDEO is timed against the shell"
}

# The SDRAM controller takes clk_sys's signals at the second clk_mem edge only (cap), and changes q0/q1 at the first
# only (upd), three before the next clk_sys edge: tb/de25/sgb_sdram.sh checks both.
set sgb_req [sgb_regs {*|emu|sdram|a0[*] *|emu|sdram|a1[*] *|emu|sdram|d0[*] *|emu|sdram|ds0 *|emu|sdram|we0 *|emu|sdram|p0 *|emu|sdram|p1 *|emu|sdram|v0 *|emu|sdram|v1 *|emu|sdram|rep0 *|emu|sdram|o_rd0 *|emu|sdram|o_wr0 *|emu|sdram|o_rd1} "SDRAM requests"]
set sgb_ret [sgb_regs {*|emu|sdram|q0[*] *|emu|sdram|q1[*]} "SDRAM read data"]
foreach fam {pal ntsc} {
	if {[get_collection_size $sgb_mem($fam)] == 0 || [get_collection_size $sgb_sys($fam)] == 0} { continue }
	if {[get_collection_size $sgb_req] > 0} {
		set_multicycle_path -from $sgb_sys($fam) -to $sgb_req -end -setup 2
		set_multicycle_path -from $sgb_sys($fam) -to $sgb_req -end -hold 1
	}
	if {[get_collection_size $sgb_ret] > 0} {
		set_multicycle_path -from $sgb_ret -to $sgb_sys($fam) -start -setup 3
		set_multicycle_path -from $sgb_ret -to $sgb_sys($fam) -start -hold 2
	}
}

# as SGB.sdc: static after the video mode settles
set_false_path -from [sgb_regs {*|emu|en216p} en216p]

# asynchronous inputs of first flops: the region FSM's samples on CLK_50M, the selectors' enables, the SDRAM's start
set_false_path -to [sgb_regs {*|emu|pll|s_pal[0] *|emu|pll|s_ntsc[0] *|emu|pll|s_idle[0] *|emu|pll|s_want[0]} "region FSM synchronisers"]
set_false_path -to [sgb_regs {*|emu|pll|sel_*|a0 *|emu|pll|sel_*|b0} "selector enables"]
set_false_path -to [sgb_regs {*|emu|sdram_init_sr[0]} "SDRAM init synchroniser"]
