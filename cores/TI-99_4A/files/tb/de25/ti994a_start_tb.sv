// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core (Ti994a.sv, its SDRAM controller, the console's netlist) from power-up, on a chip that still holds old
// data: ti994a_start.sh. The chip answers by function only; its timing is ti994a_sdram.sh's subject.
`timescale 1ns/1ps
module pll(input refclk, input rst, output outclk_0, output outclk_1, output locked);
assign outclk_0 = refclk, outclk_1 = refclk;
reg [7:0] c = 0;
always @(posedge refclk) if(!c[7]) c <= c + 1'd1;
assign locked = c[7];
endmodule
module de25_sdram_clk(input clk, output SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule
module ltc2308 #(parameter A = 1, B = 1, C = 1)(input reset, input clk, inout [3:0] ADC_BUS, output [11:0] dout, output dout_sync);
assign dout = 0, dout_sync = 0;
endmodule
module video_freak(input VGA_DE_IN, input [11:0] ARX, ARY, input [9:0] CROP_SIZE, input [4:0] CROP_OFF, input [2:0] SCALE,
	output VGA_DE, output [12:0] VIDEO_ARX, VIDEO_ARY);
assign VGA_DE = VGA_DE_IN, VIDEO_ARX = ARX, VIDEO_ARY = ARY;
endmodule
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input clock0, input [widthad_a-1:0] address_a, input [width_a-1:0] data_a, input wren_a, output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
initial for(int i = 0; i < numwords_a; i++) mem[i] = 0;
always @(posedge clock0) begin if(wren_a) mem[address_a] <= data_a; q_a <= mem[address_a]; end
endmodule
module spram #(parameter addr_width = 8, data_width = 8, mem_init_file = " ", mem_name = "MEM")
	(input clock, input [addr_width-1:0] address, input [data_width-1:0] data, input enable, wren, output [data_width-1:0] q, input cs);
a5_spram_sz #(addr_width, data_width, 2**addr_width, mem_init_file, mem_name) ram(.*, .enable(1'b1), .cs(1'b1));
endmodule

// the picture: how many pixels of the last frame differ from its first one, and a hash of it
module video_mixer #(parameter LINE_LENGTH = 0, GAMMA = 0)(input CLK_VIDEO, ce_pix, output CE_PIXEL, input scandoubler, hq2x, inout [21:0] gamma_bus,
	input [7:0] R, G, B, input HSync, VSync, HBlank, VBlank, HDMI_FREEZE, output [7:0] VGA_R, VGA_G, VGA_B, output VGA_VS, VGA_HS, VGA_DE);
assign CE_PIXEL = ce_pix, VGA_R = R, VGA_G = G, VGA_B = B, VGA_VS = VSync, VGA_HS = HSync, VGA_DE = ~(HBlank | VBlank);
reg [23:0] first; reg vb = 0; reg [31:0] h = 0; int n = 0, odd = 0, frame = 0;
always @(posedge CLK_VIDEO) if(ce_pix) begin
	vb <= VBlank;
	if(!HBlank && !VBlank) begin
		if(n == 0) first <= {R,G,B};
		else if({R,G,B} != first) odd <= odd + 1;
		n <= n + 1; h <= {h[30:0], h[31]} ^ {8'd0, R, G, B};
	end
	if(VBlank && !vb && n != 0) begin
		tb.odd = odd; tb.hash = h; tb.frame = frame + 1;
		frame <= frame + 1; n <= 0; odd <= 0; h <= 0;
	end
end
endmodule

// the host: status[0], one file at index 0 over a lane of GAP (sys/hps_ocram_rx.sv, lw_link_seq), status[0] off
module hps_io #(parameter CONF_STR = "", VDNUM = 1, BLKSZ = 2)(input clk_sys, inout [383:0] HPS_BUS, output [1:0] buttons, output [63:0] status, input [63:0] status_in,
	input status_set, input [15:0] status_menumask, output forced_scandoubler, output [21:0] gamma_bus,
	input [31:0] sd_lba[VDNUM], input [5:0] sd_blk_cnt[VDNUM], input [VDNUM-1:0] sd_rd, sd_wr, output [VDNUM-1:0] sd_ack, output [8:0] sd_buff_addr,
	output [7:0] sd_buff_dout, input [7:0] sd_buff_din[VDNUM], output sd_buff_wr, output [VDNUM-1:0] img_mounted, output [31:0] img_size,
	output reg ioctl_download, output reg [7:0] ioctl_index, output reg ioctl_wr, output reg [26:0] ioctl_addr, output reg [7:0] ioctl_dout,
	output [31:0] ioctl_file_ext, input ioctl_wait, output [10:0] ps2_key, input [2:0] ps2_kbd_led_use, ps2_kbd_led_status, output [24:0] ps2_mouse, output [31:0] joystick_0, joystick_1);
reg r0 = 0; assign status = {63'd0, r0};
assign buttons = 0, forced_scandoubler = 0, gamma_bus = 0, sd_ack = 0, sd_buff_addr = 0, sd_buff_dout = 0, sd_buff_wr = 0, img_mounted = 0, img_size = 0;
assign ioctl_file_ext = 0, ps2_key = 0, ps2_mouse = 0, joystick_0 = 0, joystick_1 = 0;
reg [7:0] rom[0:1048575];
int len, fd, i = 0, t = 0, g = 0, start = 14000, gap = 5; reg [1:0] ls = 1; reg stb = 0, done = 0; string f;
initial begin
	{ioctl_download, ioctl_wr, ioctl_addr, ioctl_dout, ioctl_index} = 0;
	void'($value$plusargs("start=%d", start)); void'($value$plusargs("gap=%d", gap));
	if(!$value$plusargs("file=%s", f)) $fatal(1, "no file");
	fd = $fopen(f, "rb"); len = $fread(rom, fd); $fclose(fd);
	if(len != 196608) $fatal(1, "the file has %0d bytes, wanted 196608", len);
end
always @(posedge clk_sys) begin
	t <= t + 1; stb <= 0; ioctl_wr <= 0;
	if(t == start) r0 <= 1;
	if(t == start + 2000 && !done) begin ioctl_download <= 1; ls <= 1; g <= 0; end
	if(ioctl_download) begin
		if(ls == 0) begin stb <= 1; ls <= 1; g <= 0; end
		else if(ls == 2) ls <= 0;
		else if(ioctl_wait) g <= 0;
		else if(g != gap - 1) g <= g + 1;
		else if(i + stb < len) ls <= 2;
		else begin ioctl_download <= 0; done <= 1; end
		if(stb) begin ioctl_wr <= 1; ioctl_addr <= 27'(i); ioctl_dout <= rom[i]; i <= i + 1; end
	end
	else if(done) r0 <= 0;
end
endmodule

module tb(input clk);
int odd = 0, hash = 0, frame = 0, frames = 0, cyc = 0, k = 0, reads = 0, lost = 0, old = 0, high = 0, sd, cs; reg [31:0] x, w0;
wire [12:0] A; wire [1:0] BA; wire [15:0] DQ; wire DQML, DQMH, nCS, nCAS, nRAS, nWE;
emu emu(.CLK_50M(clk), .RESET(cyc < 13000), .HDMI_WIDTH(12'd1280), .HDMI_HEIGHT(12'd720), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ),
	.SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_nCS(nCS), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nWE(nWE));
// the chip: commands at the falling edge, CAS latency 2; the word stands around the third rising edge after READ
reg [15:0] mem[0:16777215]; reg [12:0] row[0:3]; reg [15:0] q0, q1, q2; reg [2:0] e = 0; reg [23:0] a;
assign DQ = e[2] ? q2 : 16'hZZZZ;
wire dl = emu.ioctl_download; reg dl1 = 0;
initial begin
	x = 0; w0 = 0; sd = 0; void'($value$plusargs("seed=%d", sd)); void'($value$plusargs("word=%h", w0)); x = sd;
	for(int i = 0; i < 16777216; i++) begin
		if(sd != 0) begin x = x ^ (x << 13); x = x ^ (x >> 17); x = x ^ (x << 5); mem[i] = x[23:8]; end
		else mem[i] = w0[15:0];
	end
	// the state the CPU's machine powers up in: 0 (do_pc_read, what Quartus Prime Pro's report shows) or do_blwp00
	if($value$plusargs("cs=%d", cs)) begin emu.console.cpu.`CPU_STATE = 7'(cs); emu.console.cpu.`CPU_NEXT = 7'(cs); end
	void'($value$plusargs("frames=%d", frames));
end
task check; int o; reg [15:0] v, was;
	x = sd;
	for(int i = 0; i < 16777216; i++) begin
		if(sd != 0) begin x = x ^ (x << 13); x = x ^ (x >> 17); x = x ^ (x << 5); was = x[23:8]; end else was = w0[15:0];
		o = i * 2; v = 0;                        // boot0.rom's five parts, as Ti994a.sv places them
		if(o < 'h10000) v = f(o); else if(o >= 'h80000 && o < 'h86000) v = f(o - 'h80000 + 'h10000);
		else if(o >= 'h86000 && o < 'h90000) v = f(o - 'h86000 + 'h16000); else if(o >= 'hB0000 && o < 'hBA000) v = f(o - 'hB0000 + 'h20000);
		else if(o >= 'hFE000 && o < 'h104000) v = f(o - 'hFE000 + 'h2A000);
		else if(o >= 'h200000) begin if(mem[i] !== was) high++; continue; end
		else begin if(mem[i] !== 0) begin old++; if(old <= 3) $display("OLD word at %h: %h", o, mem[i]); end continue; end
		if(mem[i] !== v) begin lost++; if(lost <= 3) $display("LOST word at %h: %h, the file has %h", o, mem[i], v); end
	end
	if(lost + old + high + reads == 0) $display("ok   memory: the file is there, 0 below 2 MB, old data above; %0d clocks", cyc);
	else $display("FAIL memory: %0d words of the file lost, %0d old words below 2 MB, %0d changed above, %0d reads by the CPU during the file", lost, old, high, reads);
endtask
function [15:0] f(int i); f = {emu.hps_io.rom[i], emu.hps_io.rom[i+1]}; endfunction
always @(negedge clk) begin
	cyc <= cyc + 1; dl1 <= dl; if(k != 0) k <= k + 1; if(dl1 && !dl) k <= 1;
	e <= {e[1:0], 1'b0}; q1 <= q0; q2 <= q1;
	if(!nCS) case({nRAS, nCAS, nWE})
		3'b011: row[BA] <= A;
		3'b101: begin q0 <= mem[{BA, A[8:0], row[BA]}]; e[0] <= 1; if(dl) reads <= reads + 1; end
		3'b100: begin a = {BA, A[8:0], row[BA]}; if(!DQML) mem[a][7:0] = DQ[7:0]; if(!DQMH) mem[a][15:8] = DQ[15:8]; end
		default: ;
	endcase
	if(k == 100) begin check; if(frames == 0) $finish; end   // the CPU is still in reset
	if(k == 0 && cyc > 40000000) begin $display("FAIL the file never ended"); $finish; end
	if(frames != 0 && frame >= frames) begin
		$display("%s picture: frame %0d has %0d pixels unlike its border, hash %h", odd > 5000 ? "ok  " : "FAIL", frame, odd, hash); $finish;
	end
end
endmodule
