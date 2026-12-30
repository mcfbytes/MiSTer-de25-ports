// SPDX-License-Identifier: GPL-3.0-or-later
// What tb/de25/snk_emu_tb.sv has to know of this core: Time Soldiers
`define GAME_FULL  'h600000
`define GAME_SHORT 'h004000
`define GAME_PCB   16'h0906      // the MRA's index 1, the first byte lowest
`define GAME_PCB_N 2
`define GAME_LINES 224
`define GAME_OPTX  128'd0          // status bits that are the other way round in this core's menu: 8 where the turned picture is the default
`define GAME_A     {emu.m68k_a[23:1], 1'b0}
`define GAME_WR    (!emu.m68k_rw && !emu.m68k_as_n)
`define GAME_SHARED 16'h0408
`define GAME_NOW { emu.m68k_a[23:1], emu.m68k_dout, emu.m68k_din, emu.m68k_as_n, emu.m68k_rw, emu.m68k_uds_n, emu.m68k_lds_n, emu.m68k_dtack_n, emu.m68k_ipl0_n, emu.m68k_ipl1_n, \
	emu.z80_addr, emu.z80_dout, emu.z80_din, emu.MREQ_n, emu.IORQ_n, emu.z80_rd_n, emu.z80_wr_n, emu.M1_n, emu.z80_nmi_n, emu.z80_wait_n, emu.opll_sample, emu.opn_fm_sample, \
	emu.opn_psg_sample, emu.dac, emu.sdram_addr, emu.sdram_req, emu.sdram_ack, emu.sdram_valid, emu.sdram_valid ? emu.sdram_q : 32'd0, emu.hc, emu.vc, emu.rgb, \
	emu.hbl_delay, emu.vbl_delay, emu.hsync, emu.vsync, emu.selected_rotary1, emu.selected_rotary2, emu.p1, emu.cpu_reset_sync, emu.cpu_paused, emu.sprite_overrun, \
	emu.mcu_addr, emu.mcu_wh, emu.mcu_wl, emu.mcu_din, emu.hs_address[14:0], emu.hs_write, emu.tile_bank }
