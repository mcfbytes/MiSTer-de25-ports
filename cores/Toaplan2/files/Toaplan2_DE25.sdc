# SPDX-License-Identifier: GPL-3.0-or-later
# Toaplan2's own constraints on the DE25-Nano, read after the shell's: Arcade-Toaplan2.sdc with this board's names and chip.
# derive_pll_clocks and derive_clock_uncertainty are the shell's. The core's logic has one clock, outclk0 (81 MHz).

# the PLL's locked output goes through two flops of the core's clock: the first one samples an asynchronous signal
set tp_lock [get_registers -nowarn {*|emu|pll_lock_s[0]}]
if {[get_collection_size $tp_lock] == 0} {
	post_message -type critical_warning "Toaplan2_DE25.sdc: no register emu|pll_lock_s\[0\]: its false path is not applied"
} else {
	set_false_path -to $tp_lock
}

# SDRAM_CLK is outclk1 of the core's PLL (de25/core_mhz; de25/NOTES.md, "Phase")
set tp_sdck [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
set tp_clk  [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk0}]
if {[get_collection_size $tp_sdck] != 1 || [get_collection_size $tp_clk] != 1} {
	post_message -type critical_warning "Toaplan2_DE25.sdc: the core PLL's clocks are not found: the SDRAM pins are not constrained"
} else {
	create_generated_clock -name SDRAM_CLK -source [get_clock_info -targets $tp_sdck] [get_ports {SDRAM_CLK}]

	# IS42VM16320G-6 at CL2: tAC 8 ns, tOH 1.8 ns taken, inputs: setup 1.5 ns, hold 1.0 ns. Board: 0 to 0.5 ns each way, an estimate.
	set_input_delay  -clock SDRAM_CLK -max 9.0  [get_ports {SDRAM_DQ[*]}]
	set_input_delay  -clock SDRAM_CLK -min 1.8  [get_ports {SDRAM_DQ[*]}]
	# the controller takes a word on the second edge after the SDRAM's clock edge that puts it out
	set_multicycle_path -setup -end -from [get_clocks {SDRAM_CLK}] -to $tp_clk 2
	set tp_sdout [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_DQML SDRAM_DQMH SDRAM_nCS SDRAM_nRAS SDRAM_nCAS SDRAM_nWE}]
	set_output_delay -clock SDRAM_CLK -max 2.0  $tp_sdout
	set_output_delay -clock SDRAM_CLK -min -1.5 $tp_sdout

	# the controller drives the bus three clocks longer than its WRITE, so the pads' release has a clock more of hold
	set tp_oe [get_registers -nowarn {*|emu|sdram|ram|dq_oe*}]
	if {[get_collection_size $tp_oe] == 0} {
		post_message -type critical_warning "Toaplan2_DE25.sdc: no register emu|sdram|ram|dq_oe: its hold exception is not applied"
	} else {
		set_multicycle_path -hold -end -from $tp_oe -to [get_ports {SDRAM_DQ[*]}] 1
	}
}

# T80: its registers, z180_q and the bus helper's WAIT into T80's registers get 2 clocks (no T80 enable on the clock after any of
# them changes: upstream's own exception and its proof, Arcade-Toaplan2.sdc), with this tool's names
set tp_t80 {*|emu|board|snd_z80|z80|chip|}
set tp_cen_only {WZ[*]* IR[*]* ISet[*]* XY_State[*]* MCycles[*]* DO[*]* Alternate* Read_To_Reg_r[*]* Arith16_r* BTR_r*
	Z16_r* ALU_Op_r[*]* Save_ALU_r* PreserveC_r* XY_Ind* I_RXDD* Z_IOX* MULU_Prod32[*]* MULU_Fakt1[*]* RegAddrA_r[*]*
	RegAddrB_r[*]* RegAddrC[*]* IncDecZ* RegBusA_r[*]* BusA[*]* BusB[*]* RFSH_n* TState[*]* MCycle[*]* Pre_XY_F_M[*]*
	Halt_FF* NMICycle* IntCycle* No_BTR* Auto_Wait_t1* Auto_Wait_t2* M1_n* BusReq_s* BusAck*}
set tp_dirset {ACC[*]* F[*]* Ap[*]* Fp[*]* I[*]* R[*]* SP[*]* PC[*]* A[*]* IStatus[*]* IntE_FF1* IntE_FF2*
	Regs|RegsH[*]* Regs|RegsL[*]*}
set tp_names {}
foreach n [concat $tp_cen_only $tp_dirset] { lappend tp_names "$tp_t80$n" }
set tp_mc_to   [get_registers -nowarn $tp_names]
set tp_mc_from [get_registers -nowarn [concat $tp_names {*|emu|board|snd_z80|z180_q* *|emu|board|mcu|helper|wreg*}]]
if {[get_collection_size $tp_mc_from] == 0 || [get_collection_size $tp_mc_to] == 0} {
	post_message -type critical_warning "Toaplan2_DE25.sdc: no register of the T80: its multicycle is not applied"
} else {
	set_multicycle_path -setup -end -from $tp_mc_from -to $tp_mc_to 2
	set_multicycle_path -hold  -end -from $tp_mc_from -to $tp_mc_to 1
	post_message -type info "Toaplan2_DE25.sdc: T80 multicycle on [get_collection_size $tp_mc_from] source and [get_collection_size $tp_mc_to] destination registers"
}
