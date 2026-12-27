// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/svi_lock.sh: one of the two machines. `emu` whole, with stand-ins for hps_io, the PLL, the SDRAM controller and the
// ADC that take their values from this module's ports. The SDRAM controllers have a bench of their own (svi_sdram.sh).
`timescale 1ns/1ps
module svi_side(
	input clk, rst,
	input [31:0] status, input [1:0] buttons, input [10:0] ps2_key, input [31:0] joy0, joy1,
	input dl, dl_wr, input [15:0] dl_index, input [26:0] dl_addr, input [7:0] dl_data,
	input [2:0] mounted, input ro, input [63:0] size, input [2:0] ack, input [13:0] ba, input [7:0] bd, input bw,
	input adc,
	output [31:0] cpu, output [31:0] bus, output [29:0] mem, output [29:0] vram, output [30:0] rgb, output [31:0] vga, output [25:0] ar,
	output [31:0] snd, output [7:0] leds, output [2:0] rd, wr, output [31:0] lba[3], output [7:0] bq[3], output [31:0] tape, output [31:0] misc,
	output dl_wait);

wire rst_sys;
`ifdef UP
// the port passes RESET through this module; here upstream's text gets the same, so that both start in one clock
de25_rst_sync hold(.clk(clk), .src(rst), .q(rst_sys));
`else
assign rst_sys = rst;
`endif
wire [7:0] VGA_R, VGA_G, VGA_B; wire VGA_HS, VGA_VS, VGA_DE, CE_PIXEL, LED_USER; wire [1:0] VGA_SL, LED_DISK;
wire [15:0] AUDIO_L, AUDIO_R; wire [12:0] VIDEO_ARX, VIDEO_ARY;
emu emu(.CLK_50M(clk), .RESET(rst_sys), .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B), .VGA_HS(VGA_HS), .VGA_VS(VGA_VS),
	.VGA_DE(VGA_DE), .VGA_SL(VGA_SL), .CE_PIXEL(CE_PIXEL), .AUDIO_L(AUDIO_L), .AUDIO_R(AUDIO_R), .LED_USER(LED_USER), .LED_DISK(LED_DISK),
	.VIDEO_ARX(VIDEO_ARX), .VIDEO_ARY(VIDEO_ARY), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .OSD_STATUS(1'b0));

assign cpu = {emu.reset, emu.ce_cpu_p, emu.ce_cpu_n, emu.cpu_m1_n, emu.cpu_iorq_n, emu.ram_ce_n, emu.ram_rd_n, emu.ram_we_n, emu.ram_do, emu.cpu_ram_a};
assign bus = {emu.ay_port_b, emu.svi_row, emu.isRam, emu.open_bus, emu.fdc_dout_en, emu.m806_dout_en, emu.ram_di, emu.fdc_dout_en ? emu.fdc_dout : emu.m806_dout};
assign mem = {emu.mega_on, emu.mega_q, 3'd0, emu.ram_a};
assign vram = {emu.vram_a, emu.vram_we, emu.vram_do, emu.vram_di[6:0]};
assign rgb = {emu.show80, emu.hblank, emu.vblank, emu.hsync, emu.vsync, 2'd0, emu.R, emu.G, emu.B};
assign vga = {2'd0, CE_PIXEL, VGA_SL, VGA_HS, VGA_VS, VGA_DE, VGA_R, VGA_G, VGA_B};
assign ar = {VIDEO_ARX, VIDEO_ARY};
assign snd = {AUDIO_L, AUDIO_R};
assign leds = {5'd0, LED_USER, LED_DISK};
assign rd = emu.sd_rd; assign wr = emu.sd_wr; assign dl_wait = emu.ioctl_wait;
genvar g; generate for (g = 0; g < 3; g = g + 1) begin : sd assign lba[g] = emu.sd_lba[g]; assign bq[g] = emu.sd_buff_din[g]; end endgenerate
assign tape = {emu.motor, emu.CAS_dout, emu.CAS_status, emu.turbo_active, emu.cas_out, emu.CAS_pos};
assign misc = {emu.m806_wait, emu.m806_ramdis, emu.m806_video, emu.m806_hs, emu.m806_vs, emu.m806_de, emu.rec_active, emu.rec_busy, emu.rec_full,
	emu.tape_hint_show, emu.info_req, emu.pending, emu.svi_audio_in, emu.CAS_rd, emu.mega_req, emu.mega_ack, emu.m806_on, emu.fdc_on, 6'd0, emu.svi_col};
endmodule

module pll(input refclk, input rst, output outclk_0,
`ifndef UP
	output outclk_1,
`endif
	output locked);
assign outclk_0 = svi_side.clk; assign locked = ~svi_side.rst;
`ifndef UP
assign outclk_1 = svi_side.clk;
`endif
endmodule
`ifndef UP
module de25_sdram_clk(input clk, output SDRAM_CLK); assign SDRAM_CLK = clk; endmodule
`endif

// rtl/sdram.sv's ports and handshake, 11 clocks a word, the address taken with the request
module sdram(input init, clk, inout [15:0] SDRAM_DQ, output [12:0] SDRAM_A, output SDRAM_DQML, SDRAM_DQMH, output [1:0] SDRAM_BA,
	output SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS, SDRAM_CKE, input [1:0] wtbt, input [24:0] addr, output reg [15:0] dout,
	input [15:0] din, input we, rd, output reg ready);
reg [7:0] mem[0:33554431]; reg we_r = 0, rd_r = 0; reg [3:0] n = 0; reg [24:0] a;
initial begin ready = 1; dout = 0; end
always @(posedge clk) begin
	we_r <= we; rd_r <= rd;
	if (we & ~we_r) begin mem[addr] <= din[7:0]; ready <= 0; n <= 10; end
	else if (rd & ~rd_r) begin a <= addr; ready <= 0; n <= 11; end
	else if (n != 0) begin n <= n - 1'd1; if (n == 1) begin ready <= 1; dout <= {8'd0, mem[a]}; end end
end
endmodule

module ltc2308_tape #(parameter HIST_LOW = 16, HIST_HIGH = 64, ADC_RATE = 48000, CLK_RATE = 50000000, NUM_CH = 1)
	(input reset, input clk, inout [3:0] ADC_BUS, output reg dout, output active);
always @(posedge clk) dout <= svi_side.adc;
assign active = 1;
endmodule

// hps_io's ports that Svi328.sv connects, straight from the bench
module hps_io #(parameter CONF_STR = "", VDNUM = 1, BLKSZ = 2)
	(input clk_sys, inout [`ifdef UP 45 `else 383 `endif :0] HPS_BUS, output [1:0] buttons, output [127:0] status, output forced_scandoubler,
	inout [21:0] gamma_bus, output ioctl_download, ioctl_wr, output [26:0] ioctl_addr, output [7:0] ioctl_dout, output [15:0] ioctl_index, input ioctl_wait,
	input [15:0] status_menumask, output [2:0] img_mounted, output img_readonly, output [63:0] img_size, input [31:0] sd_lba[VDNUM],
	input [5:0] sd_blk_cnt[VDNUM], input [2:0] sd_rd, sd_wr, output [2:0] sd_ack, output [13:0] sd_buff_addr, output [7:0] sd_buff_dout,
	input [7:0] sd_buff_din[VDNUM], output sd_buff_wr, input info_req, input [7:0] info, output [10:0] ps2_key, output [31:0] joystick_0, joystick_1);
assign gamma_bus[20:0] = {clk_sys, 20'd0};
assign {forced_scandoubler, buttons, status} = {1'b0, svi_side.buttons, 96'd0, svi_side.status};
assign {ioctl_download, ioctl_wr, ioctl_addr, ioctl_dout, ioctl_index} = {svi_side.dl, svi_side.dl_wr, svi_side.dl_addr, svi_side.dl_data, svi_side.dl_index};
assign {img_mounted, img_readonly, img_size} = {svi_side.mounted, svi_side.ro, svi_side.size};
assign {sd_ack, sd_buff_addr, sd_buff_dout, sd_buff_wr} = {svi_side.ack, svi_side.ba, svi_side.bd, svi_side.bw};
assign {joystick_0, joystick_1, ps2_key} = {svi_side.joy0, svi_side.joy1, svi_side.ps2_key};
endmodule

`ifdef UP
// rtl/bram.vhd's spram as its altsyncram settings read: a write gives the new data
module spram #(parameter addr_width = 8, data_width = 8) (input clock, input [addr_width-1:0] address, input [data_width-1:0] data, input wren,
	output reg [data_width-1:0] q);
reg [data_width-1:0] mem[0:2**addr_width-1];
initial begin q = 0; for (int i = 0; i < 2**addr_width; i++) mem[i] = 0; end
always @(posedge clock) begin if (wren) mem[address] <= data; q <= wren ? data : mem[address]; end
endmodule
`else
// the M20K under ram_a5.sv: a wrong word during a write, which DONT_CARE allows
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input clock0, input [widthad_a-1:0] address_a, input [width_a-1:0] data_a, input wren_a, output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem[0:numwords_a-1];
initial begin q_a = 0; for (int i = 0; i < numwords_a; i++) mem[i] = 0; end
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? ~data_a : mem[address_a]; end
endmodule
`endif
