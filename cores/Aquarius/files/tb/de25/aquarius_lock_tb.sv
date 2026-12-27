// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/aquarius_lock.sh: `emu` whole, as upstream's text (AQ_UP) or as the DE25 build reads it, on a random Z80 program with random
// keys, pads, tapes, a cartridge and resets. Prints a running sum of every output and of the CPU's bus (H), and how often each moved (C).
// +set: the CPU speed, the RAM size, the scandoubler. Inputs change on the falling edge, 1 ns after it.
`timescale 1ns/1ps

module hps_io #(parameter CONF_STR = "") (
	input  wire        clk_sys,
`ifdef AQ_UP
	inout  wire [45:0] HPS_BUS,
`else
	inout  wire [383:0] HPS_BUS,
`endif
	inout  wire [21:0] gamma_bus,
	output reg  [10:0] ps2_key = 0,
	output reg  [31:0] joystick_0 = 0, joystick_1 = 0,
	output reg   [1:0] buttons = 0,
	output reg         forced_scandoubler = 0,
	output reg  [31:0] status = 0,
	output reg         ioctl_wr = 0,
	output reg  [26:0] ioctl_addr = 0,
	output reg   [7:0] ioctl_dout = 0,
	output reg         ioctl_download = 0,
	output reg  [15:0] ioctl_index = 0
);
assign gamma_bus = 22'd0;
endmodule

module pll(input wire refclk, input wire rst, output wire outclk_0);
assign outclk_0 = refclk;
endmodule

`ifdef AQ_UP
// rtl/gen_dpram.vhd: altsyncram, BIDIR_DUAL_PORT, unregistered outputs, input clock enables, own write shown, contents 0; and the entity's defaults
module gen_dpram #(parameter AW = 8, parameter DW = 8) (
	input wire [AW-1:0] address_a, input wire [AW-1:0] address_b, input wire clock_a, input wire clock_b,
	input wire [DW-1:0] data_a, input wire [DW-1:0] data_b = 0, input wire enable_a = 1'b1, input wire enable_b = 1'b1,
	input wire wren_a = 1'b0, input wire wren_b = 1'b0, output reg [DW-1:0] q_a, output reg [DW-1:0] q_b);
reg [DW-1:0] mem [0:2**AW-1];
always @(posedge clock_a) if (enable_a) begin if (wren_a) begin mem[address_a] <= data_a; q_a <= data_a; end else q_a <= mem[address_a]; end
always @(posedge clock_b) if (enable_b) begin if (wren_b) begin mem[address_b] <= data_b; q_b <= data_b; end else q_b <= mem[address_b]; end
endmodule
`endif

module tb;
reg clk = 0, rst = 1;
always #8.73 clk = ~clk;
wire  [7:0] vr, vg, vb;
wire        vde, vhs, vvs, ce, lu;
wire  [1:0] ld;
wire [15:0] al, ar;
emu dut(.CLK_50M(clk),
`ifndef AQ_UP
	.PLL_REFCLK(clk), .PLL_REFRST(1'b0),
`endif
	.RESET(rst), .HPS_BUS(), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080),
	.CE_PIXEL(ce), .VGA_R(vr), .VGA_G(vg), .VGA_B(vb), .VGA_DE(vde), .VGA_HS(vhs), .VGA_VS(vvs), .LED_USER(lu), .LED_DISK(ld), .AUDIO_L(al), .AUDIO_R(ar),
	.LFB_FMT(6'd0), .LFB_BASE(32'd0), .LFB_WIDTH(12'd0), .LFB_HEIGHT(12'd0), .LFB_STRIDE(14'd0),
	.CLK_AUDIO(1'b0), .SD_MISO(1'b0), .SD_CD(1'b1), .DDRAM_BUSY(1'b1), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0),
	.UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0), .USER_IN(7'h7F), .OSD_STATUS(1'b0));

integer set, clocks, n = 0, i, k;
integer tapes = 1;         // +tapes=0: no tape, so the CPU keeps the speed of +set
reg [63:0] h = 64'hcbf29ce484222325;
reg [31:0] st;
`define HP dut.hps_io
task next; begin @(negedge clk); #1; end endtask
// a file of random bytes, `gap` clocks a byte: 1 a cartridge, 2 a tape
task load(input int index, input int len, input int gap);
	`HP.ioctl_index = 16'(index); `HP.ioctl_addr = 0; `HP.ioctl_download = 1;
	repeat (4) next;
	for (k = 0; k < len; k = k + 1) begin
		`HP.ioctl_dout = 8'($urandom); `HP.ioctl_wr = 1; next;
		`HP.ioctl_wr = 0; repeat (gap) next;
		`HP.ioctl_addr = `HP.ioctl_addr + 1'd1; next;
	end
	repeat (4) next;
	`HP.ioctl_download = 0;
endtask

wire [63:0] o0 = {vr, vg, vb, vde, vhs, vvs, ce, lu, ld, al, dut.cass_in, dut.cass_out, dut.tape_req, dut.cpu_reset, dut.vf, dut.psg_sel, 11'd0};
wire [63:0] o1 = {dut.cpu_addr, dut.cpu_din, dut.cpu_dout, dut.cpu_rd_n, dut.cpu_wr_n, dut.cpu_mreq_n, dut.cpu_iorq_n, dut.cpu_m1_n,
	dut.key_value, dut.psg_dout, dut.video_we, dut.ram_we, dut.ext_we, 8'd0};
reg  [63:0] l0 = 0, l1 = 0;
integer c_rgb = 0, c_vs = 0, c_audio = 0, c_led = 0, c_cass_in = 0, c_cass_out = 0, c_m1 = 0, c_key = 0, c_psg = 0, c_vwe = 0, c_ramwe = 0, c_extwe = 0, c_cart = 0, c_meet = 0, c_used = 0, ph = 0;
reg stop = 0;
integer dump = 0;          // +dump=N: the first N clocks, each change of the outputs in full (D lines)
always @(posedge clk or negedge clk) if (!rst && !stop) begin     // both edges, just before the design moves
	h = ((h ^ o0) * 64'h100000001b3) ^ ({h[40:0], h[63:41]});
	h = ((h ^ o1) * 64'h100000001b3) ^ {63'd0, ^ar};
	if (n < dump && (o0 != l0 || o1 != l1)) $display("D %0d%s %h %h", n, clk ? "r" : "f", o0, o1);
	if (o0[63:40] != l0[63:40]) c_rgb++;
	if (o0[37] != l0[37]) c_vs++;
	if (o0[32:17] != l0[32:17]) c_audio++;
	if (o0[34:33] != l0[34:33]) c_led++;
	if (o0[16] != l0[16]) c_cass_in++;
	if (o0[15] != l0[15]) c_cass_out++;
	if (!o1[27] && l1[27]) c_m1++;
	if (o1[26:19] != l1[26:19]) c_key++;
	if (o1[18:11] != l1[18:11]) c_psg++;
	if (o1[10] && !l1[10]) c_vwe++;
	if (o1[9] && !l1[9]) c_ramwe++;
	if (o1[8] && !l1[8]) c_extwe++;
	if (dut.rom_loaded && o1[63:62] == 2'b11 && !o1[31] && !o1[29] && o1[47:40] != l1[47:40]) c_cart++;
	// the CPU writes a character or its colour while the picture reads the same one
	if (clk) begin
		ph = dut.video.ce_7mp ? 0 : ph + 1;
		if (dut.ce_3m5 && dut.video_we && dut.cpu_addr[9:0] == dut.vd_addr) begin
			c_meet++;
			// ... and the word goes into the picture: a character's on phase 2 of its first pixel, a colour's on phase 7
			if (dut.video.hc < 320 && dut.video.vc < 200 && (dut.cpu_addr[10] ? ph == 7 : ph == 2 && dut.video.hc[2:0] == 0)) c_used++;
		end
	end
	l0 = o0; l1 = o1;
end
always @(posedge clk) if (!rst && !stop) begin
	n = n + 1;
	if (n % 262144 == 0) $display("H %0d %h", n / 262144, h);
	if (n == clocks) begin
		stop = 1;
		$display("C rgb=%0d vs=%0d audio=%0d led=%0d cass_in=%0d cass_out=%0d m1=%0d key=%0d psg=%0d video_we=%0d ram_we=%0d ext_we=%0d cart=%0d meet=%0d used=%0d",
			c_rgb, c_vs, c_audio, c_led, c_cass_in, c_cass_out, c_m1, c_key, c_psg, c_vwe, c_ramwe, c_extwe, c_cart, c_meet, c_used);
		$display("END %h", h);
		$finish;
	end
end
initial begin
	if (!$value$plusargs("set=%d", set) || !$value$plusargs("clocks=%d", clocks)) $finish;
	void'($value$plusargs("dump=%d", dump));
	void'($value$plusargs("tapes=%d", tapes));
	#1;
	// [6:5] CPU speed; [8:7] RAM 16K, 32K, 4K, 16K; [4:2] none, HQ2x, CRT 25 %, none; [9] fast tape
	st = 0; st[6:5] = set[1:0]; st[8:7] = set[1:0] == 2 ? 2'd3 : set[1:0] == 1 ? 2'd1 : 2'd0; st[4:2] = set[1:0] == 3 ? 3'd0 : 3'(set[1:0]);
	`HP.status = st;
	repeat (100) next;
	rst = 0;
	load(1, 16384, 0);
	forever begin
		for (i = 0; i < 40; i = i + 1) begin
			repeat (30000 + $urandom % 20000) next;
			`HP.ps2_key = {~`HP.ps2_key[10], 1'($urandom), 1'b0, 8'(8'h11 + $urandom % 106)};
			`HP.joystick_0 = 32'($urandom) & 32'h3FF; `HP.joystick_1 = 32'($urandom) & 32'h3FF;
			// a tape in the middle, slow or fast; a reset ends some of them
			if (i == 5 && tapes != 0) load(2, 40, 3);
			if (i == 20 && tapes != 0) begin `HP.status = st | 32'h200; load(2, 700, $urandom % 4); end
			if (i == 35) `HP.status = st;
			if (i == 38 && $urandom % 2 == 0) begin `HP.status = st | 1; repeat (50) next; `HP.status = st; load(1, 16384, 1); end
		end
	end
end
endmodule
