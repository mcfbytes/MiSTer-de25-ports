// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/adam_lock.sh: one of the two machines. `emu` whole, with stand-ins for hps_io, the PLL and the SDRAM chip that take
// their values from this module's ports. UP: upstream's text.
`timescale 1ns/1ps
module adam_side(
	input clk, rst,
	input [31:0] status, input [1:0] buttons, input [10:0] ps2_key, input [31:0] joy0, joy1, input [15:0] jl0, jr0, jl1, jr1, input [8:0] sp0, sp1,
	input [7:0] umode, input [31:0] uspeed, input rxd,
	input dl, dl_wr, input [15:0] dl_index, input [26:0] dl_addr, input [7:0] dl_data,
	input [7:0] mounted, input ro, input [63:0] size, input [7:0] ack, input [13:0] ba, input [7:0] bd, input bw,
	output [31:0] cpu, output [7:0] din, output [15:0] ctl, output [27:0] pix, output [31:0] vga, output [31:0] snd, output [31:0] mem, output [25:0] dma,
	output [7:0] rd, wr, output [31:0] lba[8], output [7:0] bq[8], output [28:0] prn, output [3:0] eng, output [3:0] map, output [7:0] hit);

wire SDRAM_CLK, nRAS, nCAS, nWE, DQMH, DQML; wire [12:0] SA; wire [1:0] SB; wire [15:0] DQ;
wire [7:0] VGA_R, VGA_G, VGA_B; wire VGA_HS, VGA_VS, VGA_DE, CE_PIXEL; wire [1:0] VGA_SL; wire [15:0] AUDIO_L, AUDIO_R; wire TXD;
emu emu(.CLK_50M(clk), .RESET(rst), .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B), .VGA_HS(VGA_HS), .VGA_VS(VGA_VS),
	.VGA_DE(VGA_DE), .VGA_SL(VGA_SL), .CE_PIXEL(CE_PIXEL), .AUDIO_L(AUDIO_L), .AUDIO_R(AUDIO_R), .OSD_STATUS(1'b0), .UART_RXD(rxd), .UART_TXD(TXD),
	.SDRAM_CLK(SDRAM_CLK), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_nWE(nWE), .SDRAM_DQMH(DQMH), .SDRAM_DQML(DQML), .SDRAM_A(SA), .SDRAM_BA(SB), .SDRAM_DQ(DQ));
adam_lock_chip chip(.clk(SDRAM_CLK), .cmd({nRAS, nCAS, nWE}), .ba(SB), .a(SA), .dqm({DQMH, DQML}), .dq(DQ));

`define C emu.console
assign cpu = {`C.m1_n_s, `C.mreq_n_s, `C.iorq_n_s, `C.rd_n_s, `C.wr_n_s, `C.rfsh_n_s, `C.wait_n_s, `C.adamnet_ack_n, `C.d_from_cpu_s, `C.a_s};
assign din = `C.d_to_cpu_s;
assign ctl = {`C.reset_n_s, `C.nmi_n_s, `C.int_n_s, `C.adamnet_req_n, `C.clk_en_3m58_p_s, `C.psg_ready_s, emu.cart_ocm, emu.cart_pages[2:0], emu.cart_ready, emu.exp_ready,
	`C.bios_rom_ce_n_s, `C.writer_rom_ce_n_s, `C.eos_rom_ce_n_s, `C.flash_busy_s};
assign pix = {emu.hsync, emu.vsync, emu.hblank, emu.vblank, emu.mix_r, emu.mix_g, emu.mix_b};
assign vga = {3'b0, CE_PIXEL, VGA_SL, VGA_HS, VGA_VS, VGA_DE, VGA_R, VGA_G, VGA_B[7:1]};
assign snd = {`C.psg_a_audio_s[13:0], 2'b0, AUDIO_L};
assign mem = {emu.cart_d, emu.exp_q, emu.vram_di, emu.vram_we, emu.exp_absent, emu.cart_rd, emu.exp_rd, emu.exp_we, emu.cart_wr, 2'b0};
assign dma = {emu.ramb_wr, emu.ramb_rd, emu.ramb_addr, emu.ramb_dout};
assign rd = emu.sd_rd; assign wr = emu.sd_wr;
genvar g; generate for (g = 0; g < 8; g = g + 1) begin : sd assign lba[g] = emu.sd_lba[g]; assign bq[g] = emu.sd_buff_din[g]; end endgenerate
assign prn = {emu.fuji_boot_cfg_ack, emu.fuji_tx_wr, emu.fuji_tx_data, emu.fuji_rx_avail, emu.fuji_rx_avail ? emu.fuji_rx_data : 8'd0, TXD, emu.prn_strobe, emu.prn_data};
assign eng = `C.adamnet.disk_state;
assign map = {`C.addr_dec_b.upper_mem, `C.addr_dec_b.lower_mem};
assign hit = {`C.lowerexpansion_ram_ce_n_s, `C.expansion_ram_ce_n_s, `C.upper_ram_ce_n_s, `C.ram_ce_n_s, `C.cartridge_rom_ce_n_s, `C.vdp_w_n_s, `C.psg_we_n_s, `C.ay_data_rd_n_s};
endmodule

module pll(input refclk, input rst, output outclk_0, `ifndef UP output outclk_1, `endif output locked);
reg [3:0] l = 0;
always @(posedge refclk) l <= {l[2:0], ~adam_side.rst};
assign outclk_0 = refclk;
`ifdef UP
assign locked = l[3];   // the port passes `locked` through two registers: both controllers start in one clock
`else
assign outclk_1 = ~refclk; assign locked = l[1];
`endif
endmodule

// hps_io's ports that ColecoAdam.sv connects, straight from the bench
module hps_io #(parameter CONF_STR = "", VDNUM = 1)
	(input clk_sys, inout [`ifdef UP 48 `else 383 `endif :0] HPS_BUS, input ioctl_wait, inout [21:0] gamma_bus, output forced_scandoubler,
	output [1:0] buttons, output [127:0] status, output ioctl_download, ioctl_wr, output [26:0] ioctl_addr,
	output [7:0] ioctl_dout, output [15:0] ioctl_index, output [VDNUM-1:0] img_mounted, output img_readonly, output [63:0] img_size,
	input [31:0] sd_lba[VDNUM], input [VDNUM-1:0] sd_rd, sd_wr, output [VDNUM-1:0] sd_ack, output [13:0] sd_buff_addr,
	output [7:0] sd_buff_dout, input [7:0] sd_buff_din[VDNUM], output sd_buff_wr, output [31:0] joystick_0, joystick_1,
	output [15:0] joystick_l_analog_0, joystick_l_analog_1, joystick_r_analog_0, joystick_r_analog_1, output [8:0] spinner_0, spinner_1,
	output [10:0] ps2_key, output [7:0] uart_mode, output [31:0] uart_speed);
assign gamma_bus[20:0] = 21'd0;
assign {forced_scandoubler, buttons, status} = {1'b0, adam_side.buttons, 96'd0, adam_side.status};
assign {ioctl_download, ioctl_wr, ioctl_addr, ioctl_dout, ioctl_index} = {adam_side.dl, adam_side.dl_wr, adam_side.dl_addr, adam_side.dl_data, adam_side.dl_index};
assign {img_mounted, img_readonly, img_size} = {adam_side.mounted, adam_side.ro, adam_side.size};
assign {sd_ack, sd_buff_addr, sd_buff_dout, sd_buff_wr} = {adam_side.ack, adam_side.ba, adam_side.bd, adam_side.bw};
assign {joystick_0, joystick_1, ps2_key} = {adam_side.joy0, adam_side.joy1, adam_side.ps2_key};
assign {joystick_l_analog_0, joystick_r_analog_0, joystick_l_analog_1, joystick_r_analog_1} = {adam_side.jl0, adam_side.jr0, adam_side.jl1, adam_side.jr1};
assign {spinner_0, spinner_1, uart_mode, uart_speed} = {adam_side.sp0, adam_side.sp1, adam_side.umode, adam_side.uspeed};
endmodule

// The chip, CAS latency 2, commands half a clock after they leave: the word is on the bus at the third edge after the READ
// left, for one clock, as at the phase built; at any other edge there is a mark. adam_sdram.sh is the check of its rules.
module adam_lock_chip(input clk, input [2:0] cmd, input [1:0] ba, input [12:0] a, input [1:0] dqm, inout [15:0] dq);
reg [15:0] mem[0:4194303]; reg [12:0] row[0:3]; reg [15:0] q, q1, q2; reg e, e1, e2;
initial begin q = 0; q1 = 0; q2 = 0; e = 0; e1 = 0; e2 = 0; for (int i = 0; i < 4194304; i++) mem[i] = 16'(i * 40503 >> 7); end
wire [23:0] at = {ba, a[8:0], row[ba]};   // sdram.sv's order: bank, column, row
assign dq = e ? q : 16'bZ;
always @(posedge clk) begin
	q <= q2; q2 <= q1; q1 <= 16'hDEAD; e <= e2; e2 <= e1; e1 <= 0;
	if (cmd == 3'b011) row[ba] <= a;
	if (cmd == 3'b101) begin q1 <= mem[at[21:0]]; e1 <= 1; end
	if (cmd == 3'b100) begin
		if (!dqm[0]) mem[at[21:0]][7:0] <= dq[7:0];
		if (!dqm[1]) mem[at[21:0]][15:8] <= dq[15:8];
	end
end
endmodule
