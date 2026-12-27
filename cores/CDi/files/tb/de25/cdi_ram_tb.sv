// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/cdi_ram.sh: de25/rtl/cdi_ram_a5.sv's RAMs beside plain arrays that behave as the DE10's do, random traffic on
// few addresses. cdi_ram.sh also runs a copy whose arrays read X in a clock that writes the same word, as M20K may.
`timescale 1ns/1ps
module cdi_ram_tb;
parameter N = 200000;
reg clk = 0, clk2 = 0;
always #17 clk = ~clk;
always #6  clk2 = ~clk2;
integer errs = 0, seen = 0, i, k;
reg [31:0] r;

// dualport_shared_ram: byte enables, new data for the writing port's bytes, old data for the other port
reg  [10:0] a1 = 0, a2 = 0;
reg   [3:0] b1 = 0, b2 = 0;
reg         w1 = 0, w2 = 0;
reg  [31:0] d1 = 0, d2 = 0;
wire [31:0] q1, q2;
dualport_shared_ram sh (.addr1(a1), .addr2(a2), .be1(b1), .be2(b2), .data_in1(d1), .data_in2(d2), .we1(w1), .we2(w2),
	.clk(clk), .data_out1(q1), .data_out2(q2));
reg [31:0] m [0:2047];
reg [31:0] e1, e2;

// mpeg_input_stream_fifo_8k: bytes in, words out, old data
reg  [12:0] fw = 0;
reg   [7:0] fd = 0;
reg         fe = 0;
reg  [10:0] fr = 0;
wire [31:0] fq;
mpeg_input_stream_fifo_8k f8 (.waddr(fw), .wdata(fd), .we(fe), .clk(clk), .raddr(fr), .q(fq));
reg [31:0] fm [0:2047];
reg [31:0] fx;

// audio_firmware_memory: the image, then port 1's bytes seen by both ports a clock later
reg  [12:0] p1 = 0, p2 = 0;
reg   [3:0] pb = 0;
reg         pw = 0;
reg  [31:0] pd = 0;
wire [31:0] pq1, pq2;
audio_firmware_memory fw_ram (.addr1(p1), .addr2(p2), .be1(pb), .be2(4'd0), .data_in1(pd), .data_in2(32'd0), .we1(pw),
	.we2(1'b0), .clk(clk), .data_out1(pq1), .data_out2(pq2));
reg [31:0] pm [0:4249];
reg [31:0] px1, px2;
reg        pv = 0, pv2 = 0;

// ddr_luma_line_buffer: 64-bit words in, bytes out, two clocks
reg         lr = 1, lw = 0;
reg  [63:0] ld = 0;
reg   [9:0] la = 0;
wire  [7:0] lq;
ddr_luma_line_buffer lb (.clk_in(clk2), .reset(lr), .wdata(ld), .we(lw), .clk_out(clk), .raddr(la), .q(lq));
reg [63:0] lm [0:79];

task bad(input [8*9-1:0] what, input [31:0] g, input [31:0] w);
	begin errs = errs + 1; if (errs < 20) $display("FAIL %0s at %0t: %h, wanted %h", what, $time, g, w); end
endtask

initial begin
	for (i = 0; i < 2048; i = i + 1) begin m[i] = 0; fm[i] = 0; end
	$readmemh("rtl/vmpeg/fma/firmware.mem", pm);
	@(negedge clk);
	for (i = 0; i < N; i = i + 1) begin
		r = $random; a1 = {8'd0, r[2:0]}; a2 = {8'd0, r[5:3]}; b1 = r[9:6]; b2 = r[13:10]; w1 = r[14]; w2 = r[15];
		if (w1 && w2 && a1 == a2) w2 = 0;                          // undefined on the DE10
		d1 = $random; d2 = $random;
		r = $random; fw = {8'd0, r[4:0]}; fe = r[5]; fr = {8'd0, r[8:6]}; fd = r[16:9];
		p1 = 13'(r[31:17] % 1532); r = $random; p2 = r[0] ? p1 ^ 13'd1 : 13'(r[31:17] % 1532); pw = r[1]; pb = r[5:2]; pd = $random;
		// the expected answers, before this clock's writes
		e1 = m[a1]; e2 = m[a2]; fx = fm[fr]; px1 = pm[p1]; px2 = pm[p2];
		pv = !(pw && pb != 0); pv2 = !(pw && pb != 0 && p1 == p2);
		for (k = 0; k < 4; k = k + 1) begin
			if (w1 && b1[k]) begin m[a1][8*k +: 8] = d1[8*k +: 8]; e1[8*k +: 8] = d1[8*k +: 8]; end
			if (w2 && b2[k]) begin m[a2][8*k +: 8] = d2[8*k +: 8]; e2[8*k +: 8] = d2[8*k +: 8]; end
			if (pw && pb[k]) pm[p1][8*k +: 8] = pd[8*k +: 8];
		end
		if (fe) fm[fw[12:2]][8 * fw[1:0] +: 8] = fd;
		@(negedge clk);
		if (q1 !== e1) bad("shared 1", q1, e1);
		if (q2 !== e2) bad("shared 2", q2, e2);
		if (fq !== fx) bad("fifo 8k", fq, fx);
		if (pv && pq1 !== px1) bad("firmw 1", pq1, px1);
		if (pv2 && pq2 !== px2) bad("firmw 2", pq2, px2);
		seen = seen + 1;
	end
	w1 = 0; w2 = 0; fe = 0; pw = 0;
	repeat (50) begin
		@(negedge clk2); lr = 1; @(negedge clk2); lr = 0;
		for (i = 0; i < 80; i = i + 1) begin
			lw = 1; ld = {$random, $random}; lm[i] = ld; @(negedge clk2);
			lw = 0; r = $random; repeat (r[1:0]) @(negedge clk2);
		end
		@(negedge clk);
		for (i = 0; i < 640; i = i + 1) begin
			la = i[9:0];
			// the byte of the address before stands until the clock edge
			#1 if (i > 0 && lq !== lm[(i - 1) / 8][8 * ((i - 1) % 8) +: 8]) bad("line held", {24'd0, lq}, {24'd0, lm[(i - 1) / 8][8 * ((i - 1) % 8) +: 8]});
			@(negedge clk);
			if (lq !== lm[i / 8][8 * (i % 8) +: 8]) bad("line", {24'd0, lq}, {24'd0, lm[i / 8][8 * (i % 8) +: 8]});
		end
	end
	if (errs == 0 && seen == N) $display("PASS cdi_ram: %0d clocks", N);
	else $display("FAIL cdi_ram: %0d errors in %0d clocks", errs, seen);
	$finish;
end
endmodule
