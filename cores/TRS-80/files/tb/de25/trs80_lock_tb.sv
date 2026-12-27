// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/trs80_lock.sh: `trs80` on a program of random opcodes. Prints a running sum of all outputs (H lines) and how often each group
// changed (C line). The program is loaded at 0000 and at C000, random bytes as a tape at 10000. Inputs change on the falling edge.
`timescale 1ns/1ps
module tb;
reg clk = 0;
always #11.743 clk = ~clk;
integer      set, clocks, n, i;
string       romf;
reg    [7:0] rom [0:12287];
reg          reset = 1, go = 1, wr = 0, rxd = 1;
reg   [16:0] da = 0;
reg    [7:0] dd = 0, od = 0;
reg    [7:0] j0 = 0;
reg   [10:0] key = 0;
wire         m1, hs, vs, hb, vb, ce, led, txd, rts, dtr, rd, we;
wire  [13:0] oa;
wire  [23:0] rgb;
wire   [8:0] audio;
wire   [7:0] din, sdin, burst, be;
wire  [15:0] stack;
wire  [31:0] lba, speed;
wire   [3:0] sr, sw;
wire  [28:0] dda;
wire  [63:0] ddd;
wire         omi = set == 2;
wire   [1:0] oc = set == 0 ? 2'd0 : set == 1 ? 2'd1 : set == 2 ? 2'd2 : 2'd3;
assign speed = set == 0 ? 32'd9600 : set == 1 ? 32'd300 : set == 2 ? 32'd110 : 32'd31250;
trs80 u(.reset(reset), .clk42m(clk), .cpum1_out(m1), .omikron(omi), .omkr_addr(oa), .omkr_data(od), .reset_mapper(reset), .RGB(rgb), .HSYNC(hs), .VSYNC(vs),
	.hblank(hb), .vblank(vb), .ce_pix(ce), .skin(1'b0), .LED(led), .audiomix(audio), .joy0(j0), .joy1(8'd0), .joytype(set[1:0]),
	.ps2_key(key), .kybdlayout(set[0]), .disp_color(set[1:0]), .lcasetype(set[1]), .overscan(set[1:0]), .overclock(oc), .flicker(set[0]), .debug(set == 3),
	.dn_clk(clk), .dn_go(go), .dn_wr(wr), .dn_rd(1'b0), .dn_addr(da), .dn_data(dd), .dn_din(din), .loader_download(1'b0), .execute_addr(16'h1234),
	.execute_enable(1'b0), .execute_method(2'd0), .exec_stack(stack), .debug_select_line(set[0]), .dbg_max_addr(16'h5678), .dbg_min_addr(16'h9ABC), .img_mounted(4'd0),
	.img_readonly(4'd0), .img_size(32'd0), .sd_lba(lba), .sd_rd(sr), .sd_wr(sw), .sd_ack(1'b0), .sd_buff_addr(9'd0), .sd_buff_dout(8'd0), .sd_buff_din(sdin),
	.sd_dout_strobe(1'b0), .UART_TXD(txd), .UART_RXD(rxd), .UART_RTS(rts), .UART_CTS(j0[0]), .UART_DTR(dtr), .UART_DSR(j0[1]),
	.uart_mode(set == 3 ? 8'd0 : 8'd1), .uart_speed(speed), .DDRAM_BUSY(1'b0), .DDRAM_BURSTCNT(burst), .DDRAM_ADDR(dda), .DDRAM_DOUT(64'd0),
	.DDRAM_DOUT_READY(1'b0), .DDRAM_RD(rd), .DDRAM_DIN(ddd), .DDRAM_BE(be), .DDRAM_WE(we), .load_state(1'b0), .save_state(1'b0), .ss_slot(2'd0));
always @(posedge clk) od <= rom[oa % 12288];
wire [63:0] out0 = {rgb, audio, oa, hs, vs, hb, vb, ce, led, m1, txd, rts, dtr, sr, 3'd0};
wire [63:0] out1 = {lba, sw, sdin, stack, rd, we, 2'd0};
reg  [63:0] h = 64'hcbf29ce484222325, last = 0;
integer     c_rgb = 0, c_vs = 0, c_audio = 0, c_txd = 0, c_m1 = 0, c_dtr = 0, c_rts = 0;
// serial bytes at the setting's rate: 32 times baud_div clocks a bit
integer     bitlen, bt = 0, bn = 0;
reg   [9:0] sh = 10'h3FF;
initial begin
	if (!$value$plusargs("rom=%s", romf) || !$value$plusargs("set=%d", set) || !$value$plusargs("clocks=%d", clocks)) $finish;
	$readmemh(romf, rom);
	bitlen = 32 * (set == 0 ? 'h8b : set == 1 ? 'h8aa * 2 - 1 : set == 2 ? 'h22a6 : 'h2b);
	repeat (20) @(negedge clk);
	for (i = 0; i < 2 * 12288 + 4096; i = i + 1) begin
		@(negedge clk);
		wr = 1; da = i < 12288 ? 17'(i) : i < 24576 ? 17'(17'hC000 + i - 12288) : 17'(17'h10000 + i - 24576);
		dd = i < 24576 ? rom[i % 12288] : 8'($urandom);
	end
	@(negedge clk); wr = 0; go = 0;
	repeat (100) @(negedge clk);
	reset = 0;
	for (n = 1; n <= clocks; n = n + 1) begin
		@(negedge clk);
		if (n % 40000 == 0) begin j0 = 8'($urandom); key = {~key[10], 1'($urandom), 1'b0, 8'(8'h15 + $urandom % 80)}; end
		bt = bt + 1;
		if (bt >= bitlen) begin
			bt = 0; rxd = sh[0]; sh = {1'b1, sh[9:1]}; bn = bn + 1;
			if (bn >= 12) begin bn = 0; sh = {1'b1, 8'($urandom), 1'b0}; end
		end
		h = ({h[56:0], h[63:57]} ^ out0) * 64'h100000001b3;
		h = (h ^ out1) * 64'h100000001b3;
		if (rgb != last[63:40]) c_rgb = c_rgb + 1;
		if (audio != last[39:31]) c_audio = c_audio + 1;
		if (vs != last[15]) c_vs = c_vs + 1;
		if (m1 != last[10]) c_m1 = c_m1 + 1;
		if (txd != last[9]) c_txd = c_txd + 1;
		if (rts != last[8]) c_rts = c_rts + 1;
		if (dtr != last[7]) c_dtr = c_dtr + 1;
		last = out0;
		if (n % 262144 == 0) $display("H %0d %h", n / 262144, h);
	end
	$display("C rgb=%0d vs=%0d audio=%0d m1=%0d txd=%0d rts=%0d dtr=%0d", c_rgb, c_vs, c_audio, c_m1, c_txd, c_rts, c_dtr);
	$display("END %h", h);
	$finish;
end
endmodule
