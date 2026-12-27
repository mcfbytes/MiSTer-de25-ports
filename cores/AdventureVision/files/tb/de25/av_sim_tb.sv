// SPDX-License-Identifier: GPL-3.0-or-later
// av_sim.sh's bench: AdventureVision.sv as it is, with stand-ins for hps_io and the PLL. av_sim.cpp drives it.
module av_sim_tb
(
	input  wire        clk,          // 44 MHz
	input  wire        rst,
	input  wire        dl, wr,
	input  wire [26:0] a,
	input  wire  [7:0] d,
	input  wire [15:0] index,
	input  wire [31:0] joy0, joy1,
	input  wire [127:0] status,
	output wire        csys, ce, hs, vs, de,
	output wire  [7:0] r, g, b,
	output wire [15:0] aud,
	output wire [12:0] arx, ary,
	output wire [11:0] cart_a,
	output wire        cart_rd,
	output wire        rvs           // the raster's own vertical sync, on clk_sys
);
emu emu(.CLK_50M(clk), .RESET(rst), .CE_PIXEL(ce), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .VGA_R(r), .VGA_G(g), .VGA_B(b),
	.AUDIO_L(aud), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .VIDEO_ARX(arx), .VIDEO_ARY(ary));
assign csys    = emu.clk_sys;
assign rvs     = ~emu.vsync_n;
assign cart_a  = emu.av_bus_a;
assign cart_rd = ~emu.av_cart_select;
endmodule

module pll(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
reg [1:0] n = 0;
always @(posedge refclk) n <= n + 2'd1;
assign outclk_0 = n[1] & ~rst;
assign outclk_1 = refclk;
assign locked   = 1;
endmodule

module hps_io #(parameter CONF_STR = "")
(
	input  wire        clk_sys,
	input  wire        HPS_BUS,
	input  wire        EXT_BUS,
	inout  wire [21:0] gamma_bus,
	output wire        ioctl_download, ioctl_wr,
	output wire [26:0] ioctl_addr,
	output wire  [7:0] ioctl_dout,
	input  wire        ioctl_wait,
	output wire [15:0] ioctl_index,
	output wire [31:0] joystick_0, joystick_1,
	output wire        forced_scandoubler,
	output wire  [1:0] buttons,
	output wire [127:0] status,
	input  wire [15:0] status_menumask,
	output wire [10:0] ps2_key
);
assign gamma_bus[20:0] = {clk_sys, 20'd0};
assign ioctl_download = av_sim_tb.dl;
assign ioctl_wr       = av_sim_tb.wr;
assign ioctl_addr     = av_sim_tb.a;
assign ioctl_dout     = av_sim_tb.d;
assign ioctl_index    = av_sim_tb.index;
assign joystick_0     = av_sim_tb.joy0;
assign joystick_1     = av_sim_tb.joy1;
assign status         = av_sim_tb.status;
assign forced_scandoubler = 0;
assign buttons        = 0;
assign ps2_key        = 0;
endmodule
