// SPDX-License-Identifier: GPL-3.0-or-later
// The automatic mount of boot.vhd against the core's start, in the core's own ZXNext.sv, hps_io.sv and sd_card.sv (tb/de25/zxn_mount.sh).
// RESET comes from the shell's own reset text (zxn_rst, cut out of sys/ by the script). Times in us after the fabric's start:
// the configuration on the DE10, FABRIC_CTRL.RELEASE on the DE25. +gpo=N Main lets the reset latch go; +mount=N the mount.
// +wait=1: no word from Main before SHELL_STAT.released (DE25) or the end of the start-up hold (DE10). +soft=1: then a soft reset, no mount.
`timescale 1ns/1ps
module zxn_mount_tb;
reg clk50 = 0; always #10 clk50 = ~clk50;
reg clk100 = 0; always #5 clk100 = ~clk100;
reg [31:30] gpo = 0; reg start = 0;
wire RESET, held;   // held: the DE25's ~released, the DE10's start-up hold
zxn_rst rst(.clk50(clk50), .clk100(clk100), .start(start), .gp_out(gpo), .reset(RESET), .held(held));
`ifdef MISTER_LW
wire [383:0] HPS_BUS;
assign HPS_BUS[94:46] = 0; assign HPS_BUS[236:95] = 0; assign HPS_BUS[382] = 0;
`else
wire [45:0] HPS_BUS;
`endif
// The core's clocks run only where something happens: the first 0.6 ms, 50 us from each edge of RESET, Main's words, the ROM's commands.
reg first = 1, near = 0, main = 0; initial #600000 first = 0;
always @(RESET) begin near = 1; #50000 near = 0; end
wire awake = first | near | main | emu.zxnext_top.busy;
reg [15:0] din = 0; reg strobe = 0, en = 0;
assign HPS_BUS[45:38] = 0; assign HPS_BUS[35:33] = {1'b0, en, strobe}; assign HPS_BUS[31:16] = din;
wire clk_sys = HPS_BUS[36];
emu emu(.CLK_50M(clk50), .RESET(RESET), .HPS_BUS(HPS_BUS), .SD_MISO(1'b1), .UART_RXD(1'b1), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080));

task word(input [15:0] w); begin
	@(posedge clk_sys) din <= w; strobe <= 1; @(posedge clk_sys) strobe <= 0; repeat(4) @(posedge clk_sys);
end endtask
task frame_end; begin @(posedge clk_sys) en <= 0; repeat(4) @(posedge clk_sys); end endtask
localparam [63:0] SIZE = 64'd2147484160;
task mount; begin                      // Main's order: the size, then the slot's bit
	en <= 1; word(16'h1d); word(SIZE[15:0]); word(SIZE[31:16]); word(SIZE[47:32]); word(SIZE[63:48]); frame_end;
	en <= 1; word(16'h1c); word(16'h0001); frame_end;
end endtask
task status(input [15:0] w); integer k; begin
	en <= 1; word(16'h1e); word(w); for(k = 0; k < 7; k = k + 1) word(0); frame_end;
end endtask
integer sectors = 0, i;
task serve; begin                      // Main's answer to a read of slot 0
	en <= 1; word(16'h0017); for(i = 0; i < 256; i = i + 1) word(16'hA500 ^ i); frame_end; sectors = sectors + 1;
end endtask

integer g = 2000, m = 60000, sre = 0, waits = 0;
realtime t0, tr = 0, tm = 0;
always @(negedge RESET) if(tr == 0 && start) tr = $realtime;
initial begin emu.hps_io.cfg = 0; emu.hps_io.status = 0; end   // registers without a value start at 0 in the chip
initial #200000000 begin $display("RESULT none in 200 ms"); $finish; end
initial begin
	if($value$plusargs("gpo=%d", g)); if($value$plusargs("mount=%d", m)); if($value$plusargs("soft=%d", sre)); if($value$plusargs("wait=%d", waits));
	#1000 start = 1; t0 = $realtime;
	if(waits) wait(held === 1'b0);
	#(g * 1000.0) gpo = 2'b10;
	main = 1; status(1); #50000 main = 0;   // as Main: status bit 0 from the first word to the session's start, then the mount
	#((m - g) * 1000.0 - 60000) main = 1; status(0); mount; tm = $realtime; #50000 main = 0;
	if(RESET) @(negedge RESET);
	#60000 $display("RESET falls at %0.3f ms, the mount ends at %0.3f ms", (tr - t0) / 1e6, (tm - t0) / 1e6);
	fork : run
		forever begin @(posedge clk_sys); if(emu.sd_rd[0]) serve; end
		begin
			wait(emu.zxnext_top.done | emu.zxnext_top.failed); #1000;
			if(sre) begin
				$display("first try: %0s", emu.zxnext_top.done ? "card" : "no card");
				main = 1; status(1); #20000 status(0); #20000 main = 0; wait(emu.zxnext_top.done | emu.zxnext_top.failed); #1000;
			end
			disable run;
		end
	join
	$display("RESULT %0s", emu.zxnext_top.done ? (sectors == 1 ? "card" : "card, no sector") : "no card");
	$finish;
end
endmodule

// The SPI side of the boot ROM (rtl/rom/bootrom.vhd, 0x045F): CMD0 again and again, then ACMD41, CMD16 and a read of sector 0.
// The ROM tries for about 4 s at 3.5 MHz; this one for TRY rounds of 0.5 ms.
module zxnext_top
(
	input [7:0] g_machine_id, input [3:0] g_board_issue, input CLK_28,
	input CLK_56, input CLK_14, input CLK_7,
	input SW_RESET, input HW_RESET, input CPU_SPEED_SW, output [1:0] CPU_SPEED, input CPU_WAIT,
	output [20:0] RAM_A_ADDR, output RAM_A_REQ, output RAM_A_RD_n, output [7:0] RAM_A_DO, input [7:0] RAM_A_DI,
	output [20:0] RAM_B_ADDR, output RAM_B_REQ, input [7:0] RAM_B_DI,
	input [10:0] ps2_key, input [24:0] ps2_mouse, input [7:0] ps2_mouse_ext,
	output reg sd_cs0_n_o, output sd_cs1_n_o, output reg sd_sclk_o, output reg sd_mosi_o, input sd_miso_i,
	output [11:0] audio_L, output [11:0] audio_R, input ear_port_i, input [11:0] joy_left, input [11:0] joy_right,
	input uart_rx_i, output uart_tx_o, output esp_reset_o, output i2c_scl_o, output i2c_sda_o, input i2c_sda_i,
	output [8:0] RGB, output RGB_VS_n, output RGB_HS_n, output RGB_VB_n, output RGB_HB_n, output RGB_NTSC, input center
);
assign CPU_SPEED = 0, RAM_A_ADDR = 0, RAM_A_REQ = 0, RAM_A_RD_n = 1, RAM_A_DO = 0, RAM_B_ADDR = 0, RAM_B_REQ = 0, sd_cs1_n_o = 1;
assign audio_L = 0, audio_R = 0, uart_tx_o = 1, esp_reset_o = 0, i2c_scl_o = 1, i2c_sda_o = 1;
assign RGB = 0, RGB_VS_n = 1, RGB_HS_n = 1, RGB_VB_n = 1, RGB_HB_n = 1, RGB_NTSC = 0;
localparam TRY = 80;
reg done = 0, failed = 0, busy = 1; reg [7:0] r; integer t, k, bad;
task xfer(input [7:0] o); integer b; begin
	for(b = 7; b >= 0; b = b - 1) begin
		@(posedge CLK_28) sd_mosi_o <= o[b]; @(posedge CLK_28) sd_sclk_o <= 1; r <= {r[6:0], sd_miso_i};
		@(posedge CLK_28); @(posedge CLK_28) sd_sclk_o <= 0;
	end
	@(posedge CLK_28);
end endtask
task cmd(input [5:0] c, input [31:0] a); integer n; begin
	xfer(8'hff); xfer({2'b01, c}); xfer(a[31:24]); xfer(a[23:16]); xfer(a[15:8]); xfer(a[7:0]); xfer(8'h95);
	n = 0; r = 8'hff; while(r == 8'hff && n < 16) begin xfer(8'hff); n = n + 1; end
end endtask
always begin
	busy = 0; sd_cs0_n_o = 1; sd_sclk_o = 0; sd_mosi_o = 1; done = 0; failed = 0; bad = 0; r = 8'hff;
	wait(SW_RESET === 1'b0);
	fork : boot
		begin wait(SW_RESET === 1'b1); disable boot; end
		begin
			busy = 1;
			for(k = 0; k < 10; k = k + 1) xfer(8'hff);
			sd_cs0_n_o = 0; t = 0; r = 8'hff;
			while(r != 8'h01 && t < TRY) begin cmd(0, 0); t = t + 1; if(r != 8'h01) begin busy = 0; #500000 busy = 1; end end
			if(r != 8'h01) failed = 1;
			else begin
				cmd(55, 0); cmd(41, 32'h40000000); if(r != 0) bad = 1;
				cmd(16, 512); if(r != 0) bad = 1;
				cmd(17, 0); if(r != 0) bad = 1;
				t = 0; while(r != 8'hfe && t < 4000) begin xfer(8'hff); t = t + 1; end
				if(r != 8'hfe) bad = 1;
				for(k = 0; k < 512; k = k + 1) begin xfer(8'hff); if(r != (k & 1 ? 8'hA5 : k >> 1)) bad = bad + 1; end
				if(bad != 0) failed = 1; else done = 1;
			end
			busy = 0; wait(SW_RESET === 1'b1);
		end
	join
end
endmodule

`ifdef MISTER_DE25
module pll(input refclk, input rst, output reg outclk_0, output reg outclk_1, output outclk_2, output outclk_3, output reg locked);
assign outclk_2 = 0, outclk_3 = 0;
`else
module pll(input refclk, output reg outclk_0, output reg outclk_1, output outclk_2, output outclk_3, output outclk_4, output reg locked);
assign outclk_2 = 0, outclk_3 = 0, outclk_4 = 0;
`endif
initial begin outclk_0 = 0; outclk_1 = 0; locked = 0; #100000 locked = 1; end
always begin wait(zxn_mount_tb.awake) #8.928 outclk_1 = 1; outclk_0 = ~outclk_0; #8.929 outclk_1 = 0; end
endmodule

module sdram
(
`ifdef MISTER_DE25
	input clk_ph, input clk_56, output reg ready,
`endif
	input init, input clk, output [7:0] RAM_A_DO, output RAM_A_WAIT, output [7:0] RAM_B_DO,
	input [20:0] RAM_A_ADDR, input RAM_A_REQ, input RAM_A_RD_n, input [7:0] RAM_A_DI, input [20:0] RAM_B_ADDR, input RAM_B_REQ,
	inout [15:0] SDRAM_DQ, output [12:0] SDRAM_A, output SDRAM_DQML, output SDRAM_DQMH, output [1:0] SDRAM_BA, output SDRAM_nCS,
	output SDRAM_nWE, output SDRAM_nRAS, output SDRAM_nCAS, output SDRAM_CLK, output SDRAM_CKE
);
assign RAM_A_DO = 0, RAM_A_WAIT = 0, RAM_B_DO = 0;
`ifdef MISTER_DE25
initial begin ready = 0; wait(init === 1'b0); #208000 ready = 1; end
`endif
endmodule

// not in question here
module ltc2308_tape #(parameter CLK_RATE = 0) (input reset, input clk, inout [3:0] ADC_BUS, output dout, output active);
assign dout = 0, active = 0;
endmodule
module tzxplayer #(parameter TZX_MS = 0)
(
	input clk, input ce, input restart_tape, input [7:0] host_tap_in, output tzx_req, input tzx_ack, output loop_start, output loop_next,
	output stop, output stop48k, output cass_read, input cass_motor
);
assign tzx_req = 0, loop_start = 0, loop_next = 0, stop = 0, stop48k = 0, cass_read = 0;
endmodule
module video_mixer #(parameter LINE_LENGTH = 0, GAMMA = 0)
(input hq2x, input scandoubler, input VSync, input HSync, input VBlank, input HBlank, output freeze_sync, input [7:0] R, input [7:0] G, input [7:0] B, output VGA_DE);
assign freeze_sync = 0, VGA_DE = 0;
endmodule
module video_freak
(input VGA_DE_IN, input [11:0] ARX, input [11:0] ARY, input [11:0] CROP_SIZE, input [4:0] CROP_OFF, input [2:0] SCALE);
endmodule
`ifndef MISTER_DE25
// the DE10's sd_card names Intel's RAM: 16 bits beside 8, two clocks, unregistered outputs
module altsyncram
(
	input clock0, input [9:0] address_a, input [15:0] data_a, input wren_a, output reg [15:0] q_a,
	input clock1, input [10:0] address_b, input [7:0] data_b, input wren_b, output reg [7:0] q_b,
	input aclr0, input aclr1, input addressstall_a, input addressstall_b, input byteena_a, input byteena_b,
	input clocken0, input clocken1, input clocken2, input clocken3, output [2:0] eccstatus, input rden_a, input rden_b
);
parameter numwords_a = 0, widthad_a = 0, width_a = 0, numwords_b = 0, widthad_b = 0, width_b = 0, address_reg_b = "", clock_enable_input_a = "",
	clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "", indata_reg_b = "", intended_device_family = "", lpm_type = "",
	operation_mode = "", outdata_aclr_a = "", outdata_aclr_b = "", outdata_reg_a = "", outdata_reg_b = "", power_up_uninitialized = "",
	read_during_write_mode_port_a = "", read_during_write_mode_port_b = "", width_byteena_a = 0, width_byteena_b = 0, wrcontrol_wraddress_reg_b = "";
reg [7:0] m [0:2047];
always @(posedge clock0) begin if(wren_a) {m[{address_a, 1'b1}], m[{address_a, 1'b0}]} <= data_a; q_a <= {m[{address_a, 1'b1}], m[{address_a, 1'b0}]}; end
always @(posedge clock1) begin if(wren_b) m[address_b] <= data_b; q_b <= m[address_b]; end
endmodule
`endif
