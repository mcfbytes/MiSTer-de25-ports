// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/tsconf_wc.sh: emu, whole; tsconf_wc.cpp drives the clocks and is the host. Prints each command on the card's SPI bus.
// It keeps tsconf_lock_tb's name, which tsconf_lock.py's hps_io looks for.
`timescale 1ps/1ps
`include "wc_models.sv"    // the PLL, clock gate and RAM models of tsconf_lock_tb.sv
module tsconf_lock_tb(input clk, input clkv, input f17, input f50, input c50, input lock,
 input ioctl_download, ioctl_wr, sd_buff_wr, sd_ack, img_mounted, input [26:0] ioctl_addr, input [7:0] ioctl_dout, sd_buff_dout,
 input [15:0] ioctl_index, input [127:0] status, input [10:0] ps2_key, input [63:0] img_size, input [13:0] sd_buff_addr,
 output [31:0] sd_lba, output sd_rd, sd_wr, output [7:0] sd_buff_din, output [7:0] R, G, B, output HS, VS, DE, CE);
wire [7:0] uart_mode=1; wire [15:0] ps2_mouse_ext=0; wire [24:0] ps2_mouse=0; wire [31:0] joystick_0=0, joystick_1=0; wire [64:0] RTC=0;
wire [15:0] DQ, AL, AR; wire [12:0] A, ARX, ARY; wire [1:0] BA, SL; wire DQML, DQMH, nCS, nCAS, nRAS, nWE, CKE, SCK, TXD, CV, LED;
emu dut(.CLK_50M(c50), .RESET(1'b0), .HDMI_WIDTH(12'd1280), .HDMI_HEIGHT(12'd720), .SDRAM_CLK(SCK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA),
	.SDRAM_DQ(DQ), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_nCS(nCS), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nWE(nWE),
	.CLK_VIDEO(CV), .VGA_R(R), .VGA_G(G), .VGA_B(B), .VGA_HS(HS), .VGA_VS(VS), .VGA_DE(DE), .CE_PIXEL(CE), .VGA_SL(SL), .VIDEO_ARX(ARX),
	.VIDEO_ARY(ARY), .AUDIO_L(AL), .AUDIO_R(AR), .LED_USER(LED), .UART_TXD(TXD), .UART_RXD(1'b1), .SD_MISO(1'b1));
reg [15:0] mem [0:(1<<23)-1]; reg [12:0] row [0:3]; reg [15:0] d1=0,d2=0; reg r1=0,r1a=0,r2=0; reg [15:0] d1a=0;
wire [22:0] ma = {BA[0], row[BA], A[8:0]};
always @(posedge SCK) begin
	r1 <= 0; r1a <= r1; d1a <= d1;
	if (!nCS) case ({nRAS, nCAS, nWE})
		3'b011: row[BA] <= A;
		3'b101: begin r1 <= 1; d1 <= mem[ma]; end
		3'b100: begin if (!DQML) mem[ma][7:0] <= DQ[7:0]; if (!DQMH) mem[ma][15:8] <= DQ[15:8]; end
		default: ;
	endcase
end
always @(posedge clk) begin r2 <= r1a; d2 <= d1a; end
assign DQ = r2 ? d2 : 16'hzzzz;
// the commands
longint cyc = 0; reg sck_d = 0; reg [7:0] mo = 0; reg [2:0] bc = 0; integer cb = 0; reg [47:0] c;
always @(posedge clk) begin
	cyc <= cyc + 1; sck_d <= dut.sdclk;
	if (dut.sdclk && !sck_d) begin
		mo = {mo[6:0], dut.sdmosi}; bc <= bc + 1'd1;
		if (bc == 7) begin
			if (cb == 0 && mo[7:6] == 1) begin c = {40'd0, mo}; cb = 1; end
			else if (cb > 0) begin c = {c[39:0], mo}; cb = cb + 1; if (cb == 6) begin $display("CMD%0d %h  %0d us", c[45:40], c[39:8], cyc / 84); cb = 0; end end
		end
	end
	if (dut.sdss) begin bc <= 0; cb = 0; end
end
endmodule
