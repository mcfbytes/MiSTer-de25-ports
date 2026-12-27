// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/wd1793.sv: upstream's text (wd_ref with wd_ref_dpram) against the DE25-Nano's in lockstep, as microdisc.vhd sets it
// (EDSK 1, RWMODE 1, one enable in 8 clocks). A small extended DSK image is mounted, read, written and read back.
`timescale 1ns/1ns
module oric_fdc_tb;
localparam TRK = 3, SEC = 5, TSIZE = 256 + SEC*256, SIZE = 256 + 2*TRK*TSIZE;
reg clk = 0; always #5 clk = ~clk;
reg reset = 1, io_en = 0, rd = 0, wr = 0, side = 0, mounted = 0, ack = 0, bwr = 0;
reg [1:0] addr = 0;
reg [7:0] din = 0, bdout = 0;
reg [8:0] baddr = 0;
reg [2:0] div = 0;
reg ce = 0;
always @(posedge clk) begin div <= div + 1'd1; ce <= div == 0; end
wire [7:0] dout[2], bdin[2]; wire [31:0] lba[2]; wire [1:0] drq, irq, busy, prep, srd, swr;
`define P(i) .clk_sys(clk), .ce(ce), .reset(reset), .io_en(io_en), .rd(rd), .wr(wr), .addr(addr), .din(din), .dout(dout[i]), \
	.drq(drq[i]), .intrq(irq[i]), .busy(busy[i]), .wp(1'b0), .size_code(3'd1), .layout(1'b0), .side(side), .ready(1'b1), \
	.img_mounted(mounted), .img_size(20'(SIZE)), .prepare(prep[i]), .sd_lba(lba[i]), .sd_rd(srd[i]), .sd_wr(swr[i]), .sd_ack(ack), \
	.sd_buff_addr(baddr), .sd_buff_dout(bdout), .sd_buff_din(bdin[i]), .sd_buff_wr(bwr), \
	.input_active(1'b0), .input_addr(20'd0), .input_data(8'd0), .input_wr(1'b0), .buff_addr(), .buff_read(), .buff_din(8'd0)
wd_ref #(.RWMODE(1), .EDSK(1)) a(`P(0));
wd1793 #(.RWMODE(1), .EDSK(1)) d(`P(1));

reg [7:0] img[0:SIZE+1023];
reg [127:0] sig = "EXTENDED CPC DSK";
reg [7:0] st, v;
integer bad = 0, clocks = 0, t, h, s, i, errs = 0, reads = 0;
function [7:0] pat(input integer t, input integer h, input integer s, input integer i); pat = 8'(t*61 + h*29 + s*17 + i*3 + (i >> 3)); endfunction
initial begin
	for (i = 0; i < SIZE + 1024; i = i + 1) img[i] = 0;
	for (i = 0; i < 16; i = i + 1) img[i] = sig[120 - 8*i +: 8];
	img[48] = TRK; img[49] = 2;
	for (t = 0; t < 2*TRK; t = t + 1) img[52 + t] = TSIZE >> 8;
	for (t = 0; t < TRK; t = t + 1) for (h = 0; h < 2; h = h + 1) begin
		i = 256 + (2*t + h)*TSIZE;
		img[i+16] = t; img[i+17] = h; img[i+20] = 1; img[i+21] = SEC;
		for (s = 0; s < SEC; s = s + 1) begin
			img[i+24+8*s] = t; img[i+25+8*s] = h; img[i+26+8*s] = s + 1; img[i+27+8*s] = 1; img[i+31+8*s] = 1;
		end
		for (s = 0; s < SEC*256; s = s + 1) img[i+256+s] = pat(t, h, s/256 + 1, s%256);
	end
end

always @(negedge clk) begin
	clocks = clocks + 1;
	if (clocks > 40 && {dout[0], bdin[0], lba[0], drq[0], irq[0], busy[0], prep[0], srd[0], swr[0]} !==
	                   {dout[1], bdin[1], lba[1], drq[1], irq[1], busy[1], prep[1], srd[1], swr[1]}) begin
		bad = bad + 1;
		if (bad < 5) $display("FAIL clock %0d: outputs differ, dout %h %h lba %0d %0d", clocks, dout[0], dout[1], lba[0], lba[1]);
	end
end

// the host: one block a request, as hps_io paces it (a byte every few clocks, ack up for the whole block)
integer k, l; reg dir;
initial forever begin
	@(posedge clk);
	if (srd[1] | swr[1]) begin
		dir = swr[1];
		repeat (100 + $urandom % 200) @(posedge clk);
		l = lba[1]*512; ack <= 1;
		repeat (10) @(posedge clk);
		for (k = 0; k < 512; k = k + 1) begin
			baddr <= k; bdout <= img[l + k];
			repeat (4) @(posedge clk);
			if (dir) img[l + k] = bdin[1]; else bwr <= 1;
			@(posedge clk) bwr <= 0;
		end
		repeat (10) @(posedge clk);
		ack <= 0;
		repeat (60) @(posedge clk);
	end
end

task cwr(input [1:0] r, input [7:0] v);
	begin @(posedge clk) begin addr <= r; din <= v; io_en <= 1; wr <= 1; end repeat (12) @(posedge clk); wr <= 0; io_en <= 0; repeat (40) @(posedge clk); end
endtask
task crd(input [1:0] r, output [7:0] v);
	begin @(posedge clk) begin addr <= r; io_en <= 1; rd <= 1; end repeat (12) @(posedge clk); v = dout[1]; rd <= 0; io_en <= 0; repeat (40) @(posedge clk); end
endtask
task done; begin wait (irq[1]); crd(0, st); end endtask
task seek(input integer t); begin cwr(3, t); cwr(0, 8'h10); done; end endtask
task rsec(input integer t, input integer h, input integer s, input integer add);
	integer n;
	begin
		seek(t); side <= h; cwr(2, s); cwr(0, 8'h80);
		for (n = 0; n < 256; n = n + 1) begin
			wait (drq[1] | irq[1]);
			crd(3, v); reads = reads + 1;
			if (v !== 8'(pat(t, h, s, n) + add)) begin errs = errs + 1; if (errs < 4) $display("FAIL t%0d h%0d s%0d byte %0d: %h", t, h, s, n, v); end
		end
		done;
		if (st[4]) begin errs = errs + 1; $display("FAIL t%0d h%0d s%0d: not found", t, h, s); end
	end
endtask
task wsec(input integer t, input integer h, input integer s, input integer add);
	integer n;
	begin
		seek(t); side <= h; cwr(2, s); cwr(0, 8'hA0);
		for (n = 0; n < 256; n = n + 1) begin wait (drq[1] | irq[1]); cwr(3, pat(t, h, s, n) + add); end
		done;
	end
endtask
initial begin
	repeat (100) @(posedge clk);
	reset <= 0;
	repeat (100) @(posedge clk);
	mounted <= 1; repeat (20) @(posedge clk); mounted <= 0;
	repeat (20) @(posedge clk);
	wait (!prep[1]);
	cwr(0, 8'h00); done;
	for (t = 0; t < TRK; t = t + 1) for (h = 0; h < 2; h = h + 1) for (s = 1; s <= SEC; s = s + 2) rsec(t, h, s, 0);
	wsec(1, 1, 2, 77); wsec(2, 0, 5, 9);
	rsec(1, 1, 2, 77); rsec(1, 1, 1, 0); rsec(1, 1, 3, 0); rsec(2, 0, 5, 9); rsec(2, 0, 4, 0);
	seek(0); cwr(2, 99); cwr(0, 8'h80); done;
	if (!st[4]) begin errs = errs + 1; $display("FAIL sector 99 was found"); end
	seek(2); for (i = 0; i < SEC + 1; i = i + 1) begin
		cwr(0, 8'hC0);
		for (s = 0; s < 6; s = s + 1) begin wait (drq[1] | irq[1]); crd(3, v); if (s == 0 && v !== 8'd2) begin errs = errs + 1; $display("FAIL read address: track %0d", v); end end
		done;
	end
	// the tables themselves: no output shows the sector counts of an extended image
	for (i = 0; i < 166; i = i + 1) if (a.genblk2.spt[i] !== d.genblk2.spt[i] || a.genblk2.tsizes[i] !== d.genblk2.tsizes[i]) begin
		errs = errs + 1; if (errs < 4) $display("FAIL entry %0d: sectors %h %h", i, a.genblk2.spt[i], d.genblk2.spt[i]);
	end
	for (i = 0; i < 1992; i = i + 1) if (a.genblk2.edsk[i] !== d.genblk2.edsk[i]) errs = errs + 1;
	if (d.genblk2.spt[TRK] !== SEC) begin errs = errs + 1; $display("FAIL side 1, track 0: %h sectors", d.genblk2.spt[TRK]); end
	if (bad == 0 && errs == 0) $display("PASS %0d clocks in step, %0d bytes read", clocks, reads);
	else $display("FAIL %0d clocks differ, %0d errors", bad, errs);
	$finish;
end
initial begin #400_000_000; $display("FAIL: no end"); $finish; end
endmodule
