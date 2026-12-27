// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/u765/u765.sv under MISTER_DE25, with the framework's RAM form: a DSK in drive 0 and an EDSK in drive 1, read and
// written through the controller's bus while a model of the disk link serves 512-byte blocks. On track 1 every
// sector crosses a block (tb/de25/cpc_fdc.sh).
`timescale 1ns/1ps
module cpc_fdc_tb;
localparam integer HALF = 7;
reg clk = 0; always #(HALF) clk = ~clk;
reg [1:0] cediv = 0; always @(posedge clk) cediv <= cediv + 1'd1;
wire ce = cediv == 0;

reg         reset = 1, a0 = 0, nRD = 1, nWR = 1;
reg   [7:0] din = 0;
wire  [7:0] dout;
reg   [1:0] img_mounted = 0;
reg  [31:0] img_size = 0;
wire [31:0] sd_lba;
wire  [1:0] sd_rd, sd_wr;
reg         sd_ack = 0, sd_buff_wr = 0;
reg   [8:0] sd_buff_addr = 0;
reg   [7:0] sd_buff_dout = 0;
wire  [7:0] sd_buff_din;
// a tenth of the disk's time: the step, the rotation and the byte clock all follow CYCLES
u765 #(.CYCLES(20'd400)) dut(.clk_sys(clk), .ce(ce), .reset(reset), .ready(2'b11), .motor(2'b11), .available(2'b11),
	.fast(1'b0), .a0(a0), .nRD(nRD), .nWR(nWR), .din(din), .dout(dout), .img_mounted(img_mounted), .img_wp(1'b0),
	.img_size(img_size), .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr));

localparam integer TRACK = 32'h1300, SIZE = 32'h100 + 2 * TRACK;   // 9 sectors of 512 bytes and the track's header
reg [7:0] img [0:1][0:16383];
integer bad = 0, reads = 0, writes = 0;
function [7:0] pat(input integer d, input integer i); pat = 8'(i * 7 + i / 256 * 13 + d * 101 + 5); endfunction
initial begin : images
	integer d, i, t, s, b;
	for (d = 0; d < 2; d = d + 1) begin
		for (i = 0; i < 16384; i = i + 1) img[d][i] = pat(d, i);
		for (i = 0; i < 256; i = i + 1) img[d][i] = 0;
		img[d][0] = d == 1 ? "E" : "M";
		img[d][8'h30] = 2; img[d][8'h31] = 1;                                     // tracks, sides
		if (d == 0) begin img[d][8'h32] = 8'h00; img[d][8'h33] = 8'h13; end       // DSK: one track size
		else begin img[d][8'h34] = 8'h13; img[d][8'h35] = 8'h13; end             // EDSK: one a track
		for (t = 0; t < 2; t = t + 1) begin
			b = 32'h100 + t * TRACK;
			for (i = 0; i < 256; i = i + 1) img[d][b + i] = 0;
			img[d][b + 32'h10] = 8'(t); img[d][b + 32'h14] = 2; img[d][b + 32'h15] = 9; img[d][b + 32'h16] = 8'h4e;
			for (s = 0; s < 9; s = s + 1) begin
				img[d][b + 32'h18 + s * 8] = 8'(t);
				img[d][b + 32'h1a + s * 8] = 8'(32'hc1 + s);
				img[d][b + 32'h1b + s * 8] = 2;
				if (d == 1) img[d][b + 32'h1f + s * 8] = 2;                       // EDSK: length 0x200
			end
		end
	end
end

// ---- the disk link: one block at a time, one byte in eight clocks
integer si, sd;
initial forever begin
	@(posedge clk);
	if (|{sd_rd, sd_wr}) begin
		if ($countones({sd_rd, sd_wr}) != 1) begin bad = bad + 1; $display("BENCH two disk requests at once"); end
		sd = 32'(sd_rd[1] | sd_wr[1]);
		if (|sd_wr) begin
			writes = writes + 1; repeat (100) @(posedge clk); sd_ack <= 1;
			for (si = 0; si < 512; si = si + 1) begin
				sd_buff_addr <= 9'(si); repeat (8) @(posedge clk);
				img[sd][{sd_lba[4:0], 9'(si)}] = sd_buff_din;
			end
		end else begin
			reads = reads + 1; repeat (100) @(posedge clk); sd_ack <= 1;
			for (si = 0; si < 512; si = si + 1) begin
				sd_buff_addr <= 9'(si); sd_buff_dout <= img[sd][{sd_lba[4:0], 9'(si)}];
				@(posedge clk); sd_buff_wr <= 1; @(posedge clk); sd_buff_wr <= 0; repeat (6) @(posedge clk);
			end
		end
		repeat (4) @(posedge clk); sd_ack <= 0; repeat (40) @(posedge clk);
	end
end

// ---- the CPU's side
task automatic rd(input a, output [7:0] v);
	a0 <= a; nRD <= 0; repeat (12) @(posedge clk); v = dout; nRD <= 1; repeat (12) @(posedge clk);
endtask
task automatic rqm(input dio);            // wait for the controller; dio 1: it has a byte for the CPU
	reg [7:0] st; integer n; n = 0; st = 0;
	do begin rd(0, st); n = n + 1; end while (!(st[7] && st[6] == dio) && n < 400000);
	if (n >= 400000) begin $display("FAIL: status %h, no request with DIO %0d", st, dio); $finish; end
endtask
task automatic put(input [7:0] v);
	rqm(0); a0 <= 1; din <= v; nWR <= 0; repeat (12) @(posedge clk); nWR <= 1; repeat (12) @(posedge clk);
endtask
task automatic get(output [7:0] v); rqm(1); rd(1, v); endtask
task automatic seek(input integer d, input integer t);
	reg [7:0] v, c;
	put(8'h0f); put(8'(d)); put(8'(t));
	do begin repeat (400) @(posedge clk); put(8'h08); get(v); end while (v == 8'h80);
	get(c);
	if (v != 8'h20 + 8'(d) || c != 8'(t)) begin bad = bad + 1; $display("BENCH seek %0d %0d: ST0 %h, cylinder %h", d, t, v, c); end
endtask
task automatic sector(input integer d, input integer t, input integer s, input integer w);
	integer i, b; reg [7:0] v; reg [7:0] r [0:6];
	b = 32'h200 + t * TRACK + s * 512;
	put(w != 0 ? 8'h45 : 8'h46);
	put(8'(d)); put(8'(t)); put(0); put(8'(32'hc1 + s)); put(2); put(8'(32'hc1 + s)); put(8'h2a); put(8'hff);
	for (i = 0; i < 512; i = i + 1)
		if (w != 0) put(pat(d, b + i) ^ 8'hff);
		else begin
			get(v);
			if (v != img[d][b + i]) begin bad = bad + 1; if (bad < 8) $display("BENCH drive %0d track %0d sector %0d byte %0d: %h, wanted %h", d, t, s, i, v, img[d][b + i]); end
		end
	for (i = 0; i < 7; i = i + 1) get(r[i]);
	if (r[0] != 8'h40 + 8'(d) || r[1] != 8'h80 || r[2] != 0 || r[5] != 8'(32'hc1 + s)) begin
		bad = bad + 1; $display("BENCH drive %0d track %0d sector %0d: result %h %h %h, R %h", d, t, s, r[0], r[1], r[2], r[5]);
	end
	if (w != 0) for (i = 0; i < 512; i = i + 1) if (img[d][b + i] != (pat(d, b + i) ^ 8'hff)) begin
		bad = bad + 1; if (bad < 8) $display("BENCH drive %0d track %0d sector %0d: image byte %0d is %h", d, t, s, i, img[d][b + i]);
	end
endtask

integer d, t, n, seed = 7;
initial begin
	repeat (200) @(posedge clk); reset <= 0;
	img_size <= SIZE;
	img_mounted <= 1; repeat (100) @(posedge clk); img_mounted <= 0; repeat (100) @(posedge clk);
	img_mounted <= 2; repeat (100) @(posedge clk); img_mounted <= 0; repeat (1000) @(posedge clk);
	for (d = 0; d < 2; d = d + 1) for (t = 1; t >= 0; t = t - 1) begin
		seek(d, t);
		sector(d, t, 0, 0); sector(d, t, 8, 0); sector(d, t, 4, 0);
		sector(d, t, 3, 1); sector(d, t, 3, 0); sector(d, t, 2, 0); sector(d, t, 4, 0);
	end
	// a disk put into one drive while the other one turns, at many places of its track
	for (n = 0; n < 24; n = n + 1) begin
		d = n & 1; seek(1 - d, 1); sector(1 - d, 1, n % 9, 0);
		repeat ($unsigned($random(seed)) % 60000) @(posedge clk);
		img_mounted[d] <= 1; repeat (100) @(posedge clk); img_mounted[d] <= 0; repeat (100) @(posedge clk);
		seek(d, 1); sector(d, 1, (n * 5) % 9, 0);
	end
	if (bad == 0 && reads > 20 && writes > 4) $display("PASS cpc_fdc: %0d blocks read, %0d written", reads, writes);
	else $display("FAIL cpc_fdc: %0d bad, %0d blocks read, %0d written", bad, reads, writes);
	$finish;
end
endmodule
