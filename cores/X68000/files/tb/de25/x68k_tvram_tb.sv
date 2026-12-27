// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/x68k_tvram.sh: de25/rtl/tvram_ddr_a5.sv on a DDR port with a fixed read latency and random BUSY. Random CPU
// reads, writes and mask writes, raster copies and video fills on a small window that shares cache entries; every CPU
// answer and every video line is compared with a plain memory. Then the CPU's wait is measured, pattern by pattern.
`timescale 1ns/1ps
module x68k_tvram_tb;
parameter N    = 20000;                // random accesses
parameter LAT  = 23;                   // rclk cycles from an accepted read to its first word: 290 ns
parameter BUSYP = 25;                  // percent of clocks with BUSY
parameter SEED = 1;

reg rclk = 0, sclk = 0, vclk = 0;
initial forever begin rclk = 1; sclk = ~sclk; #6.25 rclk = 0; #6.25; end
always #12.5 vclk = ~vclk;

integer s = SEED, fails = 0, checks = 0, i, k;
reg         rst_n = 0;
reg  [17:0] ca = 0;
reg  [15:0] cd = 0, cm = 0;
reg         crd = 0;
reg   [1:0] cwr = 0, crmw = 0;
wire [15:0] cq;
wire        cack;
reg  [16:0] cps = 0, cpd = 0;
reg   [3:0] cpp = 0;
reg         cpreq = 0;
wire        cpack;
reg  [21:0] ta0 = 0, ta1 = 0;
reg         tr0 = 0, tr1 = 0;
wire [63:0] tq0, tq1;
wire  [7:0] bcnt, be;
wire [28:0] da;
wire [63:0] din;
wire        rd, we;
reg  [63:0] dout = 0;
reg         dready = 0, busy = 1;

tvram_ddr dut(.rclk(rclk), .vclk(vclk), .ram_ce(1'b1), .rst_n(rst_n), .cpu_addr(ca), .cpu_wdat(cd), .cpu_rd(crd), .cpu_wr(cwr),
	.cpu_rmw(crmw), .cpu_rmwmask(cm), .cpu_rdat(cq), .cpu_ack(cack), .cpy_src(cps), .cpy_dst(cpd), .cpy_plane(cpp), .cpy_req(cpreq),
	.cpy_ack(cpack), .t0_addr(ta0), .t0_rd(tr0), .t0_rdat0(tq0[15:0]), .t0_rdat1(tq0[31:16]), .t0_rdat2(tq0[47:32]), .t0_rdat3(tq0[63:48]),
	.t1_addr(ta1), .t1_rd(tr1), .t1_rdat0(tq1[15:0]), .t1_rdat1(tq1[31:16]), .t1_rdat2(tq1[47:32]), .t1_rdat3(tq1[63:48]),
	.DDRAM_CLK(), .DDRAM_BURSTCNT(bcnt), .DDRAM_ADDR(da), .DDRAM_DIN(din), .DDRAM_BE(be), .DDRAM_RD(rd), .DDRAM_WE(we), .DDRAM_DOUT(dout),
	.DDRAM_DOUT_READY(dready), .DDRAM_BUSY(busy));

// the DDR: a read takes its words when it is accepted; the answers come in order, LAT clocks later at the earliest
reg [63:0] ddr [0:65535];
reg [63:0] fifo [0:4095];
integer    due [0:4095];
integer    wp = 0, rp = 0, t = 0;
always @(posedge rclk) begin
	t <= t + 1;
	if (rd && !busy) for (i = 0; i < bcnt; i = i + 1) begin fifo[wp % 4096] = ddr[da[15:0] + i]; due[wp % 4096] = t + LAT + i; wp = wp + 1; end
	if (we && !busy) for (i = 0; i < 8; i = i + 1) if (be[i]) ddr[da[15:0]][i*8 +: 8] = din[i*8 +: 8];
	if ((rd || we) && (da[28:16] != 0 || (rd && da[15:0] + bcnt > 65536))) begin fails = fails + 1; $display("%0t: address %h", $time, da); end
	dready <= 0; dout <= {2{$random(s)}};
	if (rp != wp && t >= due[rp % 4096]) begin dready <= 1; dout <= fifo[rp % 4096]; rp = rp + 1; end
	busy <= {$random(s)} % 100 < BUSYP;
end

reg [63:0] m [0:65535];                // what the text RAM must hold
initial for (i = 0; i < 65536; i = i + 1) begin m[i] = {$random(s), $random(s)}; ddr[i] = m[i]; end

real t0, wait_ns;
task cpu(input [1:0] op, input [17:0] a, input [15:0] d, input [15:0] mask, input [1:0] lanes);   // 0 read, 1 write, 2 mask write
	reg [15:0] w, x;
	begin
		@(posedge sclk); #1;
		ca = a; cd = d; cm = mask; crd = op == 0; cwr = op == 1 ? lanes : 0; crmw = op == 2 ? lanes : 0; t0 = $realtime;
		@(posedge sclk); while (!cack) @(posedge sclk);
		wait_ns = $realtime - t0;
		w = m[a[17:2]][a[1:0]*16 +: 16];
		if (op == 0) begin
			checks = checks + 1;
			if (cq !== w) begin fails = fails + 1; if (fails < 10) $display("%0t: read %h gives %h, expected %h", $time, a, cq, w); end
		end
		else begin
			x = op == 1 ? d : (w & ~mask) | (d & mask);
			if (lanes[0]) w[7:0] = x[7:0]; if (lanes[1]) w[15:8] = x[15:8];
			m[a[17:2]][a[1:0]*16 +: 16] = w;
		end
		#1 crd = 0; cwr = 0; crmw = 0;
	end
endtask

task copy(input [10:0] src, input [10:0] dst, input [3:0] planes);
	reg was;
	begin
		@(posedge sclk); #1 was = cpack; cps = src; cpd = dst; cpp = planes; cpreq = 1;
		wait (cpack != was); @(posedge sclk); #1 cpreq = 0; @(posedge sclk); @(posedge sclk);
		for (k = 0; k < 32; k = k + 1) for (i = 0; i < 4; i = i + 1)
			if (planes[i]) m[{dst, k[4:0]}][i*16 +: 16] = m[{src, k[4:0]}][i*16 +: 16];
	end
endtask

// both line buffers are asked for a line and read back
task video(input [9:0] l0, input [9:0] l1);
	begin
		@(posedge vclk); #1 ta0 = {6'd0, l0, 6'd0}; ta1 = {6'd0, l1, 6'd0}; tr0 = 1; tr1 = 1;
		@(posedge rclk); #1; while (dut.t0_miss || dut.t1_miss) begin @(posedge rclk); #1; end
		for (k = 0; k < 64; k = k + 1) begin
			@(posedge vclk); #1 ta0[5:0] = k; ta1[5:0] = k; @(posedge vclk); #1;
			checks = checks + 2;
			if (tq0 !== m[{l0, k[5:0]}] || tq1 !== m[{l1, k[5:0]}]) begin
				fails = fails + 1; if (fails < 10) $display("%0t: video lines %h %h word %h: %h %h", $time, l0, l1, k, tq0, tq1);
			end
		end
	end
endtask

function [17:0] window(input integer r);   // 3 tags of 2 x 32 words, the last raster among them
	window = {r[9] ? 7'h7f : {6'd0, r[8]}, 3'd7, r[5:0], r[7:6]};
endfunction

task pattern(input [8*18-1:0] what, input integer kind);
	real sum, worst;
	integer p, over;
	reg [17:0] a;
	begin
		sum = 0; worst = 0; over = 0; a = 18'h08000;
		for (p = 0; p < 1000; p = p + 1) begin
			case (kind)
				0: a = a + 1; 1: a = a + 18'd256; 2: a = $random(s);
				default: a = {p[9:3], 1'b0, p[2:0], 7'd9};   // eight rasters of a glyph, then the next one
			endcase
			cpu(kind == 4 ? 2 : 0, a, 16'h5a5a, 16'h0ff0, 3);
			sum = sum + wait_ns; if (wait_ns > worst) worst = wait_ns; if (wait_ns > 250) over = over + 1;
			repeat (4) @(posedge sclk);              // a 10 MHz CPU is not back at once
		end
		$display("wait, %0s: mean %0.0f ns, worst %0.0f, over 250 ns %0d of 1000", what, sum / 1000, worst, over);
	end
endtask

// the low bits of one $random follow its high bits: a choice takes the middle bits of two
function [31:0] rnd(input integer dummy);
	reg [31:0] a, b;
	begin a = $random(s); b = $random(s); rnd = {a[26:11], b[26:11]}; end
endfunction

// the window, or the lines a prefetch for the last address brings (at any word), or the last word again
reg [17:0] la = 0;
function [17:0] pick(input [31:0] r);
	case (r[31:29])
		0: pick = {la[17:4] + 14'd1, r[3:0]};
		1: pick = la + 18'd256;
		2: pick = {la[17:2], r[1:0]};
		default: pick = window(r);
	endcase
endfunction

integer j, r, copies = 0;
reg [17:0] pa;
initial begin
	repeat (20) @(posedge sclk); #1 rst_n = 1;
	for (j = 0; j < N; j = j + 1) begin
		r = rnd(0);
		if (r[31:26] == 0) begin if (|r[7:4]) copies = copies + 1; copy({r[0] ? 7'h7f : 7'd0, 3'd7, r[1]}, {r[2] ? 7'h7f : 7'd1, 3'd7, r[3]}, r[7:4]); end
		else if (r[31:26] == 1) video({r[0] ? 7'h7f : 7'd0, 3'd7}, {r[1] ? 7'h7f : 7'd1, 3'd7});
		else begin
			if (r[25:22] == 0) begin tr0 = r[21]; tr1 = r[20]; ta0 = {6'd0, 9'd0, r[18:12]}; ta1 = {6'd0, 9'd0, r[17:11]}; end
			pa = pick(rnd(0));
			cpu(r[11:10] == 0 ? 1 : r[11:10] == 1 ? 2 : 0, pa, $random(s), $random(s), r[13:12] == 0 ? 2'b11 : r[13:12]);
			la = pa;
			if (r[15:14] != 0) repeat (r[14] ? r[19:16] : r[20:16]) @(posedge sclk);
		end
	end
	for (j = 0; j < 65536; j = j + 1) if (ddr[j] !== m[j]) begin fails = fails + 1; if (fails < 10) $display("DDR word %h: %h, expected %h", j, ddr[j], m[j]); end
	tr0 = 0; tr1 = 0;
	pattern("next word", 0); pattern("one raster down", 1); pattern("random", 2); pattern("glyphs", 3); pattern("glyphs, masked", 4);
	$display("%0s: x68k_tvram, latency %0d clocks, seed %0d, %0d checks, %0d copies, %0d failures", (fails == 0 && checks > N/3 && copies > N/100) ? "PASS" : "FAIL", LAT, SEED, checks, copies, fails);
	$finish;
end
initial begin #100000000; $display("FAIL: timeout"); $finish; end
endmodule
