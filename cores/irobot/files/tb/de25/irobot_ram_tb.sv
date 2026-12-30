// SPDX-License-Identifier: GPL-3.0-or-later
// The four RAM modules of rtl/cpu/irobot_async_byte_ram.sv: upstream's (up_*, on an altsyncram) beside this board's, on random
// traffic aimed at few addresses. A read of a word that the other port writes in that clock is counted, not compared (no value is promised).
`timescale 1ns/1ps
module irobot_ram_tb;
parameter integer N = 60000;
localparam AW = 11;
reg c = 0, v = 0; always #41.336 c = ~c; initial begin #3.007; forever #25 v = ~v; end
integer seed = 1, bad = 0, n = 0, skip = 0, i;
reg [AW-1:0] a = 0, b = 0, ra = 0; reg [7:0] da = 0, db = 0; reg wa = 0, wb = 0;
wire [7:0] qa1, qa2, qb1, qb2, s1, s2, y1, y2, r1, r2, w1, w2;
up_irobot_async_cpu_sync_byte_ram #(.ADDR_WIDTH(AW)) t1(.clk(c), .cpu_addr(a), .cpu_wdata(da), .cpu_we(wa), .cpu_rdata(qa1), .device_addr(b), .device_wdata(db), .device_we(wb), .device_rdata(qb1));
irobot_async_cpu_sync_byte_ram #(.ADDR_WIDTH(AW)) t2(.clk(c), .cpu_addr(a), .cpu_wdata(da), .cpu_we(wa), .cpu_rdata(qa2), .device_addr(b), .device_wdata(db), .device_we(wb), .device_rdata(qb2));
up_irobot_async_byte_ram #(.ADDR_WIDTH(AW)) u1(.clk(c), .rd_addr(a), .wr_addr(b), .wr_data(db), .wr_en(wb), .rd_data(s1));
irobot_async_byte_ram #(.ADDR_WIDTH(AW)) u2(.clk(c), .rd_addr(a), .wr_addr(b), .wr_data(db), .wr_en(wb), .rd_data(s2));
up_irobot_sync_byte_ram #(.ADDR_WIDTH(AW)) x1(.clk(c), .rd_addr(a), .wr_addr(b), .wr_data(db), .wr_en(wb), .rd_data(y1));
irobot_sync_byte_ram #(.ADDR_WIDTH(AW)) x2(.clk(c), .rd_addr(a), .wr_addr(b), .wr_data(db), .wr_en(wb), .rd_data(y2));
up_irobot_async_byte_ram_dualclock #(.ADDR_WIDTH(AW)) d1(.rd_clk(v), .rd_addr(ra), .wr_clk(c), .wr_addr(b), .wr_data(db), .wr_en(wb), .rd_data(r1), .wr_rd_data(w1));
irobot_async_byte_ram_dualclock #(.ADDR_WIDTH(AW)) d2(.rd_clk(v), .rd_addr(ra), .wr_clk(c), .wr_addr(b), .wr_data(db), .wr_en(wb), .rd_data(r2), .wr_rd_data(w2));
reg full = 0;      // every word is written: Icarus knows no start value of this board's arrays
reg xa = 1, xb = 1, xs = 1, xs2 = 1, xr = 1; realtime wt = 0; reg [AW-1:0] wad = 0;
task ck(input ok, input [8*8-1:0] what); begin n = n + 1; if (!ok) begin bad = bad + 1; if (bad < 8) $display("     %0s differs at %0t", what, $realtime); end end endtask
always @(posedge c) begin          // what the two ports answer to this clock's question
	xa <= wb && !wa && a == b; xb <= wa && !wb && a == b; xs <= wb && a == b; xs2 <= xs; if (wb) begin wt = $realtime; wad = b; end
end
always @(posedge v) xr <= wb && ra == b || $realtime - wt < 2.0 && ra == wad;
initial begin
	for (i = 0; i < 2**AW; i = i + 1) begin @(negedge c); a = i; b = i; wa = 0; wb = 1; db = $random(seed); end   // every word known
	@(negedge c); wb = 0; wa = 1; for (i = 0; i < 2**AW; i = i + 1) begin a = i; b = ~i; da = $random(seed); @(negedge c); end
	wa = 0; repeat (4) @(negedge c); full = 1;
	for (i = 0; i < N; i = i + 1) begin
		@(negedge c);
		if (i > 3) begin
			if (xa) skip = skip + 1; else ck(qa1 === qa2, "cpu"); if (xb) skip = skip + 1; else ck(qb1 === qb2, "device");
			if (xs) skip = skip + 1; else ck(s1 === s2, "byte"); if (!xs2) ck(y1 === y2, "sync"); ck(w1 === w2, "wr_rd");
			if (^{qa1, qb1, s1, y1, w1} === 1'bx && !xa && !xb && !xs && !xs2) ck(0, "unknown");
		end
		a = {$random(seed)} % ((i & 1024) ? 2**AW : 6); b = {$random(seed)} % ((i & 1024) ? 2**AW : 6); da = $random(seed); db = $random(seed);
		wa = $random(seed); wb = $random(seed); if (a == b && wa) wb = 0;
	end
	$display("%s irobot_ram: %0d comparisons, %0d differ, %0d reads of a word being written not compared", bad || n < N ? "FAIL" : "PASS", n, bad, skip); $finish;
end
always @(negedge v) begin if (full && i > 8 && i < N && !xr) ck(r1 === r2, "video"); ra = {$random(seed)} % ((i & 1024) ? 2**AW : 6); end
endmodule
