// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/iigs_bench.sh icache: rtl/sdram_cache.sv with its lanes in a5_mlab beside upstream's text, on one random stream of
// reads, writes, commits, cache_off and resets over a few lines, with the memory's answer toggled back late. Every output is compared.
`timescale 1ns/1ps
module iigs_icache_tb;
reg clk = 0; always #5 clk = ~clk;
reg reset = 1, off = 0, commit = 0, rd = 0, wr = 0, ack = 0;
reg [23:0] addr = 0, waddr = 0; reg [15:0] wdata = 0; reg [1:0] be = 0; reg [127:0] line = 0;
wire [15:0] d0, d1, n0, n1; wire r0, r1, s0, s1, h0, h1, q0, q1; wire [23:0] a0, a1;
`define PORTS(D,N,R,S,H,Q,A) (.clk(clk), .reset(reset), .cache_off(off), .cpu_commit(commit), .cpu_addr(addr), .cpu_rd(rd), .cpu_data(D), \
	.cpu_data_now(N), .cpu_ready(R), .cpu_stall(S), .hit_now(H), .wr_stb(wr), .wr_addr(waddr), .wr_data(wdata), .wr_be(be), \
	.mem_req(Q), .mem_addr(A), .mem_line(line), .mem_ack(ack))
sdram_cache_ref #(.LINES(8), .LINE_WORDS(8), .ADDR_W(24)) a `PORTS(d0, n0, r0, s0, h0, q0, a0);
sdram_cache     #(.LINES(8), .LINE_WORDS(8), .ADDR_W(24)) b `PORTS(d1, n1, r1, s1, h1, q1, a1);
integer i, wait_n = 0, bad = 0, checks = 0, hits = 0, fills = 0, snoops = 0;
function [23:0] pick(input integer r); pick = {17'd0, r[8] & r[9], r[5:0]} | (r[12:10] == 0 ? 24'h40000 : 24'd0); endfunction
initial begin
	for(i = 0; i < 400000; i = i + 1) begin
		@(negedge clk);
		checks = checks + 1; hits = hits + (h0 && rd && !off); snoops = snoops + (h0 && wr && !off && waddr[23:3] == addr[23:3]);
		// the word on the bus counts only on a hit; the rest at all times
		if({r0, s0, h0, q0, a0} !== {r1, s1, h1, q1, a1} || (r0 && d0 !== d1) || (h0 && n0 !== n1)) begin
			bad = bad + 1; if(bad < 8) $display("FAIL %0d: ready %b%b stall %b%b hit %b%b req %b%b data %h %h now %h %h", i, r0, r1, s0, s1, h0, h1, q0, q1, d0, d1, n0, n1);
		end
		if(q0 !== ack && wait_n == 0) wait_n = 3 + $urandom_range(9);
		else if(wait_n == 1) begin ack = q0; line = {$urandom, $urandom, $urandom, $urandom}; fills = fills + 1; wait_n = 0; end
		else if(wait_n > 1) wait_n = wait_n - 1;
		reset = i < 5 || $urandom_range(9999) == 0;
		if($urandom_range(499) == 0) off = $urandom_range(3) == 0;
		commit = $urandom_range(3) == 0;
		if(!s0) begin addr = pick($urandom); rd = $urandom_range(1); end
		wr = $urandom_range(2) == 0; waddr = $urandom_range(1) ? addr : pick($urandom); wdata = $urandom; be = $urandom;
	end
	if(hits < 20000 || fills < 5000 || snoops < 5000) begin bad = bad + 1; $display("FAIL too little work"); end
	if(bad) $display("FAIL iigs_icache_tb: %0d differences", bad);
	else $display("PASS iigs_icache_tb: %0d clocks, %0d hits, %0d fills, %0d writes into a line", checks, hits, fills, snoops);
	$finish;
end
endmodule
