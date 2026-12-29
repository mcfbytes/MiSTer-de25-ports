# SPDX-License-Identifier: GPL-3.0-or-later
# NGPC.sdc for the DE25-Nano: the same path families, 2-clock setup and 1-clock hold, on Quartus Prime Pro's names
# (no entity names in a path). Every launch and capture steps on ce_t900_g, at most one clk_sys in 16.

# clk_sys (49.152 MHz) and clk_ram (98.304 MHz) are two outputs of one IOPLL, crossed with plain synchronous
# handshakes. NEVER cut them apart: ngp_cart_sdram relies on them being timed as related clocks.

proc ngpc_regs {pats what} {
	set r [get_registers -nowarn $pats]
	if {[get_collection_size $r] == 0} {
		post_message -type critical_warning "NGPC_DE25.sdc: no register $pats ($what): its constraint is not applied"
	}
	return $r
}

proc ngpc_mc2 {from to} {
	if {[get_collection_size $from] == 0 || [get_collection_size $to] == 0} { return }
	set_multicycle_path -setup -from $from -to $to 2
	set_multicycle_path -hold  -from $from -to $to 1
}

# the state register is st[*] when kept as coded and st.<name> when Quartus re-encodes it; nothing else may match
set t900_st     [ngpc_regs {*|u_seq|st[*] *|u_seq|st.*} "TLCS sequencer state"]
set t900_sr     [ngpc_regs {*|u_seq|sr[*]} "TLCS status register"]
set t900_wrpend [ngpc_regs {*|u_seq|wr_pend} "TLCS pending store"]
set t900_intreq [ngpc_regs {*|g_rf_read_split.int_req_hold} "TLCS interrupt request snapshot"]
set t900_intlvl [ngpc_regs {*|g_rf_read_split.int_level_hold[*]} "TLCS interrupt level snapshot"]
set t900_dma    [ngpc_regs {*|g_rf_read_split.dma_req_hold[*]} "TLCS DMA request snapshot"]
set t900_pause  [ngpc_regs {*|g_rf_read_split.pause_req_hold} "TLCS pause request snapshot"]
set t900_regs   [ngpc_regs {*|u_regfile|regs*} "TLCS register file"]
set t900_addr   [ngpc_regs {*|u_biu|bus_addr_r[*]} "TLCS bus address"]

foreach f [list $t900_st $t900_sr $t900_wrpend $t900_intlvl $t900_intreq $t900_dma $t900_pause] {
	ngpc_mc2 $f $t900_regs
}
foreach f [list $t900_st $t900_sr $t900_intlvl] {
	ngpc_mc2 $f $t900_addr
}

# the PLL's locked output, two flops into clk_sys: the first flop samples an asynchronous signal
set ngpc_lock [ngpc_regs {*|emu|pll_lock_s[0]} "PLL lock synchroniser"]
if {[get_collection_size $ngpc_lock] > 0} { set_false_path -to $ngpc_lock }
