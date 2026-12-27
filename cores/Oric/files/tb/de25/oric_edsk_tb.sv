// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/wd1793.sv alone with an extended image of 737,536 bytes (80 tracks, 2 sides, 17 sectors of 256 bytes), which upstream cannot
// read whole. Then a sector command during the mount scan, and a reset during it. One enable in 2 clocks, to save time.
`timescale 1ns/1ns
module oric_edsk_tb;
localparam TRK = 80, SEC = 17, TSIZE = 256 + SEC*256, SIZE = 256 + 2*TRK*TSIZE;
reg clk = 0; always #5 clk = ~clk;
reg reset = 1, io_en = 0, rd = 0, wr = 0, side = 0, mounted = 0, ack = 0, bwr = 0, ce = 0;
reg [1:0] addr = 0; reg [7:0] din = 0, bdout = 0; reg [8:0] baddr = 0;
always @(posedge clk) ce <= ~ce;
wire [7:0] dout, bdin; wire [31:0] lba; wire drq, irq, busy, prep, srd, swr;
wd1793 #(.RWMODE(1), .EDSK(1)) d(.clk_sys(clk), .ce(ce), .reset(reset), .io_en(io_en), .rd(rd), .wr(wr), .addr(addr), .din(din), .dout(dout),
	.drq(drq), .intrq(irq), .busy(busy), .wp(1'b0), .size_code(3'd1), .layout(1'b0), .side(side), .ready(1'b1),
	.img_mounted(mounted), .img_size(20'(SIZE)), .prepare(prep), .sd_lba(lba), .sd_rd(srd), .sd_wr(swr), .sd_ack(ack),
	.sd_buff_addr(baddr), .sd_buff_dout(bdout), .sd_buff_din(bdin), .sd_buff_wr(bwr),
	.input_active(1'b0), .input_addr(20'd0), .input_data(8'd0), .input_wr(1'b0), .buff_addr(), .buff_read(), .buff_din(8'd0));

reg [7:0] img[0:SIZE+1023];
reg [127:0] sig = "EXTENDED CPC DSK";
reg [7:0] st, v;
integer t, h, s, i, errs = 0, reads = 0;
function [7:0] pat(input integer t, input integer h, input integer s, input integer i); pat = 8'(t*61 + h*29 + s*17 + i*3 + (i >> 3)); endfunction
initial begin
	for (i = 0; i < 256; i = i + 1) img[i] = 0;
	for (i = SIZE; i < SIZE + 1024; i = i + 1) img[i] = 0;
	for (i = 0; i < 16; i = i + 1) img[i] = sig[120 - 8*i +: 8];
	img[48] = TRK; img[49] = 2;
	for (t = 0; t < 2*TRK; t = t + 1) img[52 + t] = TSIZE >> 8;
	for (t = 0; t < TRK; t = t + 1) for (h = 0; h < 2; h = h + 1) begin
		i = 256 + (2*t + h)*TSIZE;
		for (s = 0; s < 256; s = s + 1) img[i+s] = 0;
		img[i+16] = t; img[i+17] = h; img[i+20] = 1; img[i+21] = SEC;
		for (s = 0; s < SEC; s = s + 1) begin
			img[i+24+8*s] = t; img[i+25+8*s] = h; img[i+26+8*s] = s + 1; img[i+27+8*s] = 1; img[i+31+8*s] = 1;
		end
		for (s = 0; s < SEC*256; s = s + 1) img[i+256+s] = pat(t, h, s/256 + 1, s%256);
	end
end
task fail(input [8*40-1:0] w); begin errs = errs + 1; if (errs < 10) $display("FAIL %0s: t%0d h%0d s%0d", w, t, h, s); end endtask

integer k, l;
initial forever begin
	@(posedge clk);
	if (srd) begin
		repeat (50) @(posedge clk);
		l = lba*512; ack <= 1; repeat (16) @(posedge clk);
		for (k = 0; k < 512; k = k + 1) begin baddr <= k; bdout <= img[l + k]; bwr <= 1; @(posedge clk) bwr <= 0; @(posedge clk); end
		repeat (16) @(posedge clk); ack <= 0; repeat (30) @(posedge clk);
	end
end

task cwr(input [1:0] r, input [7:0] v);
	begin @(posedge clk) begin addr <= r; din <= v; io_en <= 1; wr <= 1; end repeat (6) @(posedge clk); wr <= 0; io_en <= 0; repeat (12) @(posedge clk); end
endtask
task crd(input [1:0] r, output [7:0] v);
	begin @(posedge clk) begin addr <= r; io_en <= 1; rd <= 1; end repeat (6) @(posedge clk); v = dout; rd <= 0; io_en <= 0; repeat (12) @(posedge clk); end
endtask
task seek(input integer t); begin cwr(3, t); cwr(0, 8'h10); wait (irq); crd(0, st); end endtask
task data;  // the sector t, h, s of a READ SECTOR command that was given
	begin
		for (i = 0; i < 256; i = i + 1) begin wait (drq | irq); crd(3, v); reads = reads + 1; if (v !== pat(t, h, s, i)) fail("wrong byte"); end
		wait (irq); crd(0, st); if (st[4]) fail("not found");
	end
endtask
task rsec; begin seek(t); side <= h; cwr(2, s); cwr(0, 8'h80); data; end endtask
task mount; begin mounted <= 1; repeat (20) @(posedge clk); mounted <= 0; repeat (20) @(posedge clk); if (!prep) fail("no scan"); end endtask
initial begin
	t = 0; h = 0; s = 0;
	repeat (100) @(posedge clk); reset <= 0; repeat (100) @(posedge clk);
	mount; wait (!prep); repeat (20) @(posedge clk);
	if (d.edsk_size !== 12'd2720) begin fail("table size"); $display("     %0d entries", d.edsk_size); end
	for (i = 0; i < 2*TRK; i = i + 1) if (d.genblk2.spt[i] !== SEC) fail("sector count");
	// entry 34t + 17h + s - 1: 2047, 2048 and 1991, 1992 are t60 h0 s8, s9 and t58 h1 s3, s4
	for (t = 0; t < TRK; t = t + 13) for (h = 0; h < 2; h = h + 1) for (s = 1; s <= SEC; s = s + 16) rsec;
	t = 58; h = 1; for (s = 3; s <= 4; s = s + 1) rsec;
	t = 60; h = 0; for (s = 8; s <= 9; s = s + 1) rsec;
	t = 79; h = 1; s = 17; rsec;
	// a read given early in the scan, of the last sector: it waits, then gives the right data
	t = 79; h = 1; s = 17; seek(t); side <= h;
	mount; repeat (30000) @(posedge clk);
	cwr(2, s); cwr(0, 8'h80); repeat (20000) @(posedge clk);
	if (!prep) fail("the scan ended too soon"); if (!busy || irq) fail("the command did not wait");
	data; if (d.edsk_size !== 12'd2720) fail("table size after a command");
	// the same, and a reset: the command is dropped, the scan is not
	mount; repeat (30000) @(posedge clk);
	cwr(2, s); cwr(0, 8'h80); repeat (100) @(posedge clk); reset <= 1; repeat (4000) @(posedge clk); reset <= 0; repeat (20) @(posedge clk);
	if (busy) fail("a command survived the reset"); if (!prep) fail("the reset ended the scan");
	wait (!prep); if (d.edsk_size !== 12'd2720) fail("table size after a reset");
	t = 40; h = 1; s = 5; rsec;
	if (errs == 0) $display("PASS %0d bytes read", reads); else $display("FAIL %0d errors", errs);
	$finish;
end
initial begin #700_000_000; $display("FAIL: no end"); $finish; end
endmodule
