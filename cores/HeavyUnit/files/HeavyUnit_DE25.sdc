# SPDX-License-Identifier: GPL-3.0-or-later
# Heavy Unit's own constraints on the DE25-Nano, read after the shell's: the DE10's HeavyUnit.sdc with this board's chip and clock names.

# SDRAM_CLK is outclk1 of the core's PLL, 7 ns after the controller's clock (de25/core_mhz)
set hu_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
if {[get_collection_size $hu_sdck] != 1} {
	post_message -type critical_warning "HeavyUnit_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk1: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $hu_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL3: tAC 5.5 ns, tOH 1.8 ns (no load); inputs: setup 1.5 ns, hold 1 ns.
	# The board: 0 to 0.5 ns for the clock's way and the same for a data or command line, an estimate (de25/NOTES.md, "Phase").
	# READ leaves on edge 0, the chip takes it at 7 ns, its word comes after 2 T + 7 + 6.5 ns and is taken at 3 T: no multicycle.
	set_input_delay  -clock SDRAM_CLK -max 6.5  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	set hu_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nCS2 SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	if {[get_collection_size $hu_sdout] != 38} { post_message -type critical_warning "HeavyUnit_DE25.sdc: not all 38 SDRAM outputs were found" }
	set_output_delay -clock SDRAM_CLK -max 2.0  $hu_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $hu_sdout
}

# the PLL's locked output and RESET, two flops into clk_sys: the first flop samples an asynchronous signal
set hu_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $hu_lock] == 0} {
	post_message -type critical_warning "HeavyUnit_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $hu_lock
}

# The 8051 (Mermaid) runs on one clock enable in eight. Upstream's multicycles, set by set: from its registers in u_regs to registers that
# take a new value from them on that enable alone. A set without a register here (synthesis may have moved it into a RAM) is only named: its paths stay at one clock.
set hu_mcu_state [get_registers -nowarn {*|emu|game|mermaid|core|u_regs|*}]
if {[get_collection_size $hu_mcu_state] == 0} {
	post_message -type critical_warning "HeavyUnit_DE25.sdc: no register emu|game|mermaid|core|u_regs|*: the 8051 has no multicycle paths"
} else {
	set hu_periph {}
	foreach hu_leaf {p0 p1 p2 p3 pcon tcon tmod tl0 tl1 th0 th1 scon sbuf_rx ie ip osc service irq_delay service_low irq_vec_hold irq_vec_l irq_sel_l irq_high_l int0_l int1_l p3_4_l p3_5_l t1_ovf} {
		lappend hu_periph "*|emu|game|mermaid|core|u_periph|${hu_leaf}" "*|emu|game|mermaid|core|u_periph|${hu_leaf}\[*\]"
	}
	set hu_serial {}
	foreach hu_leaf {tx_data tx_busy tx_bit tx_sub rxd_o txd ti_set} {
		lappend hu_serial "*|emu|game|mermaid|core|u_periph|u_serial|${hu_leaf}" "*|emu|game|mermaid|core|u_periph|u_serial|${hu_leaf}\[*\]"
	}
	foreach {hu_what hu_pats} [list \
		"registers"       [list {*|emu|game|mermaid|core|u_regs|*}] \
		"peripherals"     $hu_periph \
		"serial port"     $hu_serial \
		"board ports"     [list {*|emu|game|mermaid|board_p1[*]} {*|emu|game|mermaid|old_p0[*]} {*|emu|game|mermaid|p1_pins[*]} {*|emu|game|mermaid|coin_outputs[*]}] \
		"pending flags"   [list {*|emu|game|machine|board|bus|mermaid_command_pending} {*|emu|game|machine|board|bus|mermaid_response_pending}] \
		"response byte"   [list {*|emu|game|machine|board|bus|mermaid_response[*]}] \
		"RAM write"       [list {*|emu|game|mermaid|ram|write_data[*]} {*|emu|game|mermaid|ram|write_addr[*]} {*|emu|game|mermaid|ram|write_pending}] \
	] {
		set hu_to [get_registers -nowarn $hu_pats]
		if {[get_collection_size $hu_to] == 0} {
			post_message -type info "HeavyUnit_DE25.sdc: no register for the 8051's $hu_what: its paths stay at one clock"
		} else {
			set_multicycle_path -setup -end -from $hu_mcu_state -to $hu_to 8
			set_multicycle_path -hold  -end -from $hu_mcu_state -to $hu_to 7
		}
	}
}
