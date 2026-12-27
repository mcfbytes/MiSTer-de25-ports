// SPDX-License-Identifier: GPL-3.0-or-later
// st_sys.sh's wrapper of emu: the pins st_sys.cpp drives and the nets it watches. The clocks come from the C++ side, clk_32
// a third of clk_96 with its edges aligned, and clk_2 (the DE10-Nano's text only) where the DE25-Nano has its enables.
`timescale 1ns/1ps
module tb(input c96, input c32, input c2, input c50, input caud, input rst,
	input h_stb, input h_uio, input h_fp, input [15:0] h_din, output [15:0] h_dout, output h_wait,
	output [6:0] sd_c /*verilator public_flat_rd*/, output [12:0] sd_a, output [15:0] sd_do, input [15:0] sd_di, input sd_den,
	output [23:1] w_a, output [5:0] w_ctl, output [15:0] w_do, output [15:0] w_di, output w_dtk,
	output [27:0] w_vid, output [31:0] w_aud, output [7:0] w_misc, output w_hs, output w_dl, output w_rdy, output w_turbo,
	output [1:0] w_bc, output [23:1] w_ram_a, output w_req);
wire [15:0] DQ;
assign DQ = sd_den ? sd_di : 16'hZZZZ;
assign sd_do = DQ;
wire DQML, DQMH, nCS, nCAS, nRAS, nWE; wire [1:0] BA;
assign sd_c = {BA, DQMH, DQML, nRAS, nCAS, nWE};
`ifdef MISTER_LW
wire [383:0] HPS_BUS;
`else
wire [45:0] HPS_BUS;
`endif
assign HPS_BUS[31:16] = h_din;
assign HPS_BUS[35:33] = {h_fp, h_uio, h_stb};
assign HPS_BUS[45:38] = 8'd0;
`ifdef MISTER_LW
assign HPS_BUS[94:46] = 49'd0;
`endif
assign h_dout = HPS_BUS[15:0];
assign h_wait = HPS_BUS[37];
wire [7:0] R, G, B; wire HS, VS, DE, CEP; wire [15:0] AL, AR;
wire LED, CKV;
emu emu(.CLK_50M(c50),
`ifdef MISTER_DE25
	.PLL_REFCLK(c50), .PLL_REFRST(1'b0), .PLL_UPCLK(c50), .PLL_UPLOCKED(1'b1),
`endif
	.RESET(rst), .HPS_BUS(HPS_BUS), .CLK_VIDEO(CKV), .CE_PIXEL(CEP), .VGA_R(R), .VGA_G(G), .VGA_B(B), .VGA_HS(HS), .VGA_VS(VS),
	.VGA_DE(DE), .HDMI_WIDTH(12'd1280), .HDMI_HEIGHT(12'd720), .LFB_FMT(6'd0), .LFB_BASE(32'd0), .LFB_WIDTH(12'd0), .LFB_HEIGHT(12'd0),
	.LFB_STRIDE(14'd0), .LED_USER(LED), .CLK_AUDIO(caud), .AUDIO_L(AL), .AUDIO_R(AR), .SD_MISO(1'b0), .SD_CD(1'b1), .DDRAM_BUSY(1'b1),
	.DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0), .SDRAM_A(sd_a), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH),
	.SDRAM_nCS(nCS), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nWE(nWE), .UART_CTS(1'b1), .UART_RXD(1'b1), .UART_DSR(1'b1),
	.USER_IN(7'h7F), .OSD_STATUS(1'b0));
assign w_a = emu.mbus_a; assign w_ctl = {emu.as_n, emu.rw, emu.uds_n, emu.lds_n, emu.blitter_has_bus, emu.mcu_bgack_n};
assign w_do = emu.cpu_dout; assign w_di = emu.cpu_din; assign w_dtk = emu.dtack_n;
assign w_vid = {CEP, HS, VS, DE, R, G, B}; assign w_aud = {AL, AR};
assign w_misc = {emu.ikbd_tx, emu.fdc_irq, emu.fdc_drq, emu.mfpint_n, emu.kbd_acia_irq, emu.UART_TXD, LED, emu.reset};
assign w_hs = emu.hsync_n; assign w_dl = emu.dio_download; assign w_turbo = emu.turbo_bus;
assign w_bc = emu.bus_cycle; assign w_ram_a = emu.sdram_address; assign w_req = emu.sdram_req;
`ifdef MISTER_DE25
assign w_rdy = emu.sdram_ready;
`else
assign w_rdy = 1'b1;
`endif
endmodule

// the PLL: the C++ side's clocks, taken from the top
`ifdef MISTER_DE25
module pll(input refclk, input rst, input clk_fab, input permit_cal, output outclk_0, output outclk_1, output outclk_2, output locked);
assign outclk_2 = ~tb.c96;
`else
module pll(input refclk, output outclk_0, output outclk_1, output outclk_2, output locked);
assign outclk_2 = tb.c2;
`endif
assign outclk_0 = tb.c96; assign outclk_1 = tb.c32; assign locked = 1'b1;
endmodule
`ifndef MISTER_DE25
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "",
	oe_reg = "", power_up_high = "", width = 1)(input [width-1:0] datain_h, input [width-1:0] datain_l, input outclock, output [width-1:0] dataout,
	input aclr, input aset, input oe, input outclocken, input sclr, input sset);
assign dataout = outclock ? datain_h : datain_l;
endmodule
`endif
