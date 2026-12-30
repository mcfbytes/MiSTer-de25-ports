// SPDX-License-Identifier: GPL-3.0-or-later
// What tb/de25/snk_emu_tb.sv has to know of this core: Search and Rescue
`define GAME_FULL  'h500000
`define GAME_SHORT 'h004000
`define GAME_PCB   16'd0      // the MRA's index 1, the first byte lowest
`define GAME_PCB_N 1
`define GAME_LINES 224
`define GAME_OPTX  128'd8          // status bits that are the other way round in this core's menu: 8 where the turned picture is the default
`define GAME_A     {emu.m68k_a[23:1], 1'b0}
`define GAME_WR    (!emu.m68k_rw && !emu.m68k_as_n)
`define GAME_SHARED 16'h0420
`define GAME_NOW { emu.m68k_a[23:1], emu.m68k_dout, emu.m68k_din, emu.m68k_as_n, emu.m68k_rw, emu.m68k_uds_n, emu.m68k_lds_n, emu.m68k_dtack_n, emu.m68k_ipl0_n, \
	emu.z80_addr, emu.z80_dout, emu.z80_din, emu.MREQ_n, emu.IORQ_n, emu.z80_rd_n, emu.z80_wr_n, emu.M1_n, emu.z80_nmi_n, emu.opl_irq_n, emu.opl_dout, emu.sample, \
	emu.upd_sample_out, emu.sdram_addr, emu.sdram_req, emu.sdram_ack, emu.sdram_valid, emu.sdram_valid ? emu.sdram_q : 32'd0, emu.hc, emu.vc, emu.rgb, \
	emu.hbl_delay, emu.vbl_delay, emu.hsync, emu.vsync, emu.rotary1, emu.rotary2, emu.p1, emu.upd_start_n, emu.cpu_phi1, emu.cpu_phi2, emu.cpu_paused, emu.hs_address, emu.hs_ram_write, emu.hs_data_to_ram, emu.sprite_overrun }
