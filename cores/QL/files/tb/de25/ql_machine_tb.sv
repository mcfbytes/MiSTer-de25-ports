// SPDX-License-Identifier: GPL-3.0-or-later
// `emu` whole, as the DE25 build reads it or (without MISTER_DE25) as the DE10's, for tb/de25/ql_machine.sh. A stand-in hps_io
// loads the ROM and a microdrive image, serves the SD card's blocks, and moves keys, pads and mouse at fixed times. From the
// reset after that, every signal below is folded into a sum on every clock; the script compares the sums of both texts.
`timescale 1ns/1ps
// ---- the vendor's RAMs, both generations; a read of the word being written gives the old word in both
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1, widthad_b = 1,
	numwords_b = 2, address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = " ",
	ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
initial if (init_file != " ") begin if (width_a == 16) $readmemh("os.hex", mem); else $readmemh("ipc.hex", mem); end
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= mem[address_a]; end
generate if (operation_mode == "DUAL_PORT") begin : b always @(posedge clock1) q_b <= mem[address_b]; end endgenerate
endmodule
module altsyncram #(parameter address_aclr_a = "", address_aclr_b = "", address_reg_b = "", byte_size = 8, clock_enable_input_a = "",
	clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "", init_file = "", intended_device_family = "", lpm_hint = "",
	lpm_type = "", numwords_a = 2, numwords_b = 2, operation_mode = "", outdata_aclr_a = "", outdata_aclr_b = "",
	outdata_reg_a = "", outdata_reg_b = "", power_up_uninitialized = "", widthad_a = 1, widthad_b = 1, width_a = 1, width_b = 1,
	width_byteena_a = 1)
	(input wire clock0, clock1, aclr0, aclr1, addressstall_a, addressstall_b, clocken0, clocken1, clocken2, clocken3, rden_a, rden_b,
	input wire wren_a, wren_b, input wire [widthad_a-1:0] address_a, input wire [widthad_b-1:0] address_b,
	input wire [width_a-1:0] data_a, input wire [width_b-1:0] data_b, input wire [width_byteena_a-1:0] byteena_a, input wire byteena_b,
	output reg [width_a-1:0] q_a, output reg [width_b-1:0] q_b, output wire [2:0] eccstatus);
reg [width_a-1:0] mem [0:numwords_a-1], q1;
integer n;
initial if (operation_mode == "ROM") $readmemh("os.hex", mem);
always @(posedge clock0) begin
	if (wren_a) for (n = 0; n < width_a / 8; n = n + 1) if (byteena_a[n % width_byteena_a]) mem[address_a][n*8 +: 8] <= data_a[n*8 +: 8];
	q1 <= mem[address_a]; q_a <= q1;
end
generate if (operation_mode == "DUAL_PORT") begin : b always @(posedge clock1) q_b <= mem[address_b]; end endgenerate
endmodule

`ifndef SYS_LW_CAPS
`define SYS_LW_CAPS
`endif
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk, outclk_1 = refclk, locked = ~rst;
endmodule
`ifndef MISTER_DE25
module pll(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk;
reg [3:0] n = 4'hF; always @(posedge refclk) if (n != 0) n <= n - 1'd1;
assign locked = n == 0;
endmodule
`endif
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule

// ---- hps_io's ports as QL.sv uses them; everything by the clock count, so both texts see the same
module hps_io #(parameter CONF_STR = "", WIDE = 1)
(
	input clk_sys, inout [45:0] HPS_BUS, output [1:0] buttons, output reg [31:0] status, output forced_scandoubler, inout [21:0] gamma_bus,
	output reg [32:0] TIMESTAMP, output reg ioctl_download, output reg [15:0] ioctl_index, output reg ioctl_wr, output reg [26:0] ioctl_addr,
	output reg [15:0] ioctl_dout, input ioctl_wait, input [31:0] sd_lba [1], input sd_rd, input sd_wr, output reg sd_ack,
	output reg [12:0] sd_buff_addr, output reg [15:0] sd_buff_dout, input [15:0] sd_buff_din [1], output reg sd_buff_wr,
	output reg img_mounted, output img_readonly, output [63:0] img_size, output reg [10:0] ps2_key, output reg [24:0] ps2_mouse,
	output reg [31:0] joystick_0, output reg [31:0] joystick_1
);
integer t = 0, c = 0, rds = 0, wrs = 0, w = 0; reg [31:0] opt = 0, r = 32'h1234567; reg [63:0] sum = 0; reg wr;
reg [15:0] img [0:32767], disk [0:4095];         // the ROM; 16 blocks
integer i;
initial begin
	{status, TIMESTAMP, ioctl_download, ioctl_index, ioctl_wr, ioctl_addr, ioctl_dout, sd_ack, sd_buff_addr, sd_buff_dout, sd_buff_wr, img_mounted, ps2_key, ps2_mouse, joystick_0, joystick_1} = 0;
	$readmemh("os.hex", img); for (i = 0; i < 4096; i = i + 1) disk[i] = i * 40503 ^ 16'h5AC3;
	if (!$value$plusargs("opt=%h", opt)) opt = 0;
end
assign buttons = 0, forced_scandoubler = 0, img_readonly = 0, img_size = 64'd8 << 20, gamma_bus = 0;
localparam MDV = 3000, T0 = 25000, T1 = T0 + 32768 * 4, T2 = T1 + 2000, T3 = T2 + 2000, T4 = T3 + MDV * 4;
always @(posedge clk_sys) begin
	t <= t + 1; ioctl_wr <= 0; status <= opt; img_mounted <= t > 600 && t < 700;
	r <= {r[30:0], r[31] ^ r[21] ^ r[1] ^ r[0]};
	if (t >= T0 && t < T1) begin
		ioctl_download <= 1; ioctl_index <= 0; ioctl_addr <= 27'(t - T0) >> 2 << 1; ioctl_wr <= t[1:0] == T0[1:0] + 2'd2;
		ioctl_dout <= {img[(t - T0) >> 2][7:0], img[(t - T0) >> 2][15:8]};
	end else if (t >= T2 && t < T3) status[0] <= 1;
	else if (t >= T3 && t < T4) begin
		ioctl_download <= 1; ioctl_index <= 2; ioctl_addr <= 27'(t - T3) >> 2 << 1; ioctl_wr <= t[1:0] == T3[1:0] + 2'd2;
		ioctl_dout <= 16'(((t - T3) >> 2) * 30011);
	end else ioctl_download <= 0;
	if (t == T3 + 10) TIMESTAMP <= {1'b1, 32'h65432100};
	if (t % 90001 == 0) begin ps2_key <= {~ps2_key[10], r[8], 1'b0, r[7:0] & 8'h7F}; joystick_0[4:0] <= r[12:8] & r[17:13]; joystick_1[4:0] <= r[22:18] & r[27:23]; end
	if (t % 170003 == 0) ps2_mouse <= {~ps2_mouse[24], 2'b00, r[15], r[23], 2'b10, r[1:0], 4'd0, r[27:24], 4'd0, r[19:16]};
	// one block a request, 700 clocks after it
	sd_buff_wr <= 0;
	if (c == 0) begin if (sd_rd || sd_wr) begin c <= 1; wr <= sd_wr; end end
	else begin
		c <= c + 1;
		if (c == 700) begin sd_ack <= 1; sum <= {sum[58:0], sum[63:59]} ^ {31'd0, wr, sd_lba[0]}; w = 0; end
		if (c > 700 && c <= 700 + 256 * 8) begin
			sd_buff_addr <= 13'((c - 701) >> 3);
			if (((c - 701) & 7) == 2 && !wr) begin sd_buff_dout <= disk[{sd_lba[0][3:0], 8'((c - 701) >> 3)}]; end
			if (((c - 701) & 7) == 4 && !wr) sd_buff_wr <= 1;
			if (((c - 701) & 7) == 6 && wr) begin
				disk[{sd_lba[0][3:0], 8'((c - 701) >> 3)}] <= sd_buff_din[0];
				sum <= {sum[58:0], sum[63:59]} ^ {48'd0, sd_buff_din[0]};
			end
		end
		if (c == 2800) begin sd_ack <= 0; if (wr) wrs <= wrs + 1; else rds <= rds + 1; end
		if (c == 3000) c <= 0;
	end
end
wire loaded = t > T3;
endmodule

module ql_machine_tb;
reg clk = 0; always #5 clk = ~clk;
integer N = 4000000, TR = 0;
wire [12:0] A; wire [1:0] BA; wire [15:0] DQ; wire QL, QH, nCS, nCAS, nRAS, nWE, CEP, HS, VS, DE, L, sck, mosi, scs;
wire [7:0] VR, VG, VB; wire [1:0] LD, SL; wire [15:0] AL, AR;
emu emu(.CLK_50M(clk), .RESET(t < 20000),
`ifdef MISTER_DE25
	.PLL_REFCLK(clk), .PLL_REFRST(1'b0),
`endif
	.CLK_VIDEO(), .CE_PIXEL(CEP), .VIDEO_ARX(), .VIDEO_ARY(), .VGA_R(VR), .VGA_G(VG), .VGA_B(VB), .VGA_HS(HS), .VGA_VS(VS), .VGA_DE(DE),
	.VGA_F1(), .VGA_SL(SL), .VGA_SCALER(), .VGA_DISABLE(), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .HDMI_FREEZE(), .HDMI_BLACKOUT(),
	.HDMI_BOB_DEINT(), .LFB_FMT(6'd0), .LFB_BASE(0), .LFB_WIDTH(12'd0), .LFB_HEIGHT(12'd0), .LFB_STRIDE(14'd0), .LED_USER(L), .LED_POWER(), .LED_DISK(LD),
	.BUTTONS(), .CLK_AUDIO(clk), .AUDIO_L(AL), .AUDIO_R(AR), .AUDIO_S(), .AUDIO_MIX(), .ADC_BUS(), .SD_SCK(sck), .SD_MOSI(mosi), .SD_MISO(1'b1), .SD_CS(scs),
	.SD_CD(1'b1), .DDRAM_CLK(), .DDRAM_BUSY(1'b0), .DDRAM_BURSTCNT(), .DDRAM_ADDR(), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0), .DDRAM_RD(),
	.DDRAM_DIN(), .DDRAM_BE(), .DDRAM_WE(), .SDRAM_CLK(), .SDRAM_CKE(), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(QL), .SDRAM_DQMH(QH),
	.SDRAM_nCS(nCS), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nWE(nWE), .UART_CTS(1'b0), .UART_RTS(), .UART_RXD(1'b1), .UART_TXD(), .UART_DTR(),
	.UART_DSR(1'b0), .USER_IN(7'h7F), .USER_OUT(), .OSD_STATUS(1'b0));

// ---- the SDRAM by the clock (its timing is ql_sdram.sh's work); the DE10's wires keep the last word driven on them
reg [15:0] mem [0:(1<<21)-1], r1, r2, last; reg e1 = 0, e2 = 0; reg [11:0] row; wire [20:0] at = {row, A[8:0]};
`ifdef MISTER_DE25
wire oe = emu.sdram.dq_oe; wire [15:0] d = emu.sdram.dq_out;
`else
wire oe = emu.sdram.dq_d; wire [15:0] d = emu.sdram.dq_r;
`endif
wire [15:0] bus = oe ? d : last;
assign DQ = e2 ? r2 : 16'hzzzz;
integer k; initial for (k = 0; k < (1 << 21); k = k + 1) mem[k] = 16'(k * 40503 ^ (k >> 5));
always @(posedge clk) begin
	if (oe) last <= d;
`ifdef MISTER_DE25
	if ({nCS, nRAS, nCAS, nWE} == 4'b0100 && !oe) bad = bad + 1;
`endif
	e1 <= 0; e2 <= e1; r2 <= r1;
	case ({nCS, nRAS, nCAS, nWE})
	4'b0011: row <= A[11:0];
	4'b0101: begin r1 <= mem[at]; e1 <= 1; end
	4'b0100: begin if (!QL) mem[at][7:0] <= bus[7:0]; if (!QH) mem[at][15:8] <= bus[15:8]; end
	default: ;
	endcase
end

// ---- the sum of everything, and how much happened
integer run = 0, t = 0, bad = 0, n = 0, reads = 0, writes = 0, irqs = 0, px = 0, snd = 0, com = 0, gaps = 0, vbl = 0, mdvb = 0, shadow = 0, rtick = 0; reg [63:0] h = 1;
reg oas = 0, oa = 0, ocom = 0, ogap = 0, ovb = 0, orx = 0; reg [2:0] ofc = 0;
wire [191:0] x = {emu.cpu_addr, emu.cpu_as, emu.cpu_uds, emu.cpu_lds, emu.cpu_rw, emu.cpu_dtack, emu.cpu_ipl, emu.ce_bus_p, emu.ce_bus_n,
	emu.cpu_dout, emu.cpu_rd ? emu.cpu_din : 16'd0, VR, VG, VB, HS, VS, DE, CEP, SL, AL, L, LD, sck, mosi, scs, emu.sd_rd, emu.sd_wr, emu.sd_lba,
	nCS, nRAS, nCAS, nWE, A};
always @(posedge clk) begin
	t <= t + 1;
	// reset holds the refresh request, so the refreshes start in step only when it ends
	run <= emu.reset || !emu.hps_io.loaded ? 0 : run < 700 ? run + 1 : run;
	if (run == 600) emu.zx8302.divClk <= 0;       // the DE10's divider ran 640 times too fast in the resets (ce_rtc)
	if (run == 700) begin
		n <= n + 1;
		h <= ({h[56:0], h[63:57]} ^ x[63:0]) + ({h[40:0], h[63:41]} ^ x[127:64]) + {x[191:128]} * 64'd11400714819323198485;
		if (TR != 0 && n >= TR && n < TR + 200) $display("T %0d %h", n, x);
		if (n % 65536 == 0) $display("H %0d %h", n / 65536, h ^ emu.hps_io.sum);
		oas <= emu.cpu_as; if (oas && !emu.cpu_as) begin if (emu.cpu_rw) reads <= reads + 1; else writes <= writes + 1; end
		ofc <= emu.cpu_fc; if (&emu.cpu_fc && !(&ofc)) irqs <= irqs + 1;
		if (CEP && DE && |{VR, VG, VB}) px <= px + 1;
		oa <= AL[0]; if (oa != AL[0]) snd <= snd + 1;
		ocom <= emu.zx8302.ipc_comctrl; if (ocom && !emu.zx8302.ipc_comctrl) com <= com + 1;
		ogap <= emu.zx8302.mdv_gap; if (ogap != emu.zx8302.mdv_gap) gaps <= gaps + 1;
		orx <= emu.zx8302.mdv_rx_ready; if (!orx && emu.zx8302.mdv_rx_ready) mdvb <= mdvb + 1;
		ovb <= VS; if (VS && !ovb) vbl <= vbl + 1;
		if (emu.rom_shadow_read && emu.ce_bus_p) shadow <= shadow + 1;
`ifdef MISTER_DE25
		if (emu.ce_rtc) rtick <= rtick + 1;
`endif
	end
	if (n == N) begin
		$display("SD %0d blocks read, %0d written; the program's own check: %0d", emu.hps_io.rds, emu.hps_io.wrs, {mem[21'(24'h3DFF0 >> 1)], mem[21'(24'h3DFF2 >> 1)]});
		$display("DID %0d rounds %0d calls", {mem[21'(24'h3DFF8 >> 1)], mem[21'(24'h3DFFA >> 1)]}, mem[21'(24'h3DFF4 >> 1)]);
		$display("DID %0d reads %0d writes %0d interrupts %0d pixels %0d sound %0d comctl %0d gaps %0d mdvbytes %0d frames %0d shadow", reads, writes, irqs, px, snd, com, gaps, mdvb, vbl, shadow);
		$display("END %0d clocks, %0d writes of an undriven bus, %0d ticks of the QL's clock", n, bad, rtick);
		$finish;
	end
end
initial begin if (!$value$plusargs("n=%d", N)) N = 4000000; if (!$value$plusargs("tr=%d", TR)) TR = 0; end
endmodule
