// SPDX-License-Identifier: GPL-3.0-or-later
// aw_rom_copy between two memory models with random BUSY and latency, beside an arbiter that reads and writes in bursts
`timescale 1ns/1ps
`default_nettype none
module aw_copy_tb;
reg clk = 0; always #5 clk = ~clk;
integer seed, i, bad = 0;
localparam [25:0] F = 26'h40, L = 26'h400;          // 15 bursts of 64
function [63:0] val(input [28:0] a); val = {~a[25:0], 6'h2A, a, 3'd5}; endfunction
reg rst = 1, start = 0, stop = 0; wire busy;
wire s_rd; wire [28:0] s_addr; wire [7:0] s_burst; reg s_busy = 0; reg [63:0] s_dout; reg s_dready = 0;
reg a_rd = 0, a_we = 0; reg [28:0] a_addr = 0; reg [7:0] a_burst = 1; reg [63:0] a_din = 0; reg [7:0] a_be = 8'hFF; wire a_busy;
reg d_busy = 0; wire d_rd, d_we; wire [28:0] d_addr; wire [7:0] d_burst, d_be; wire [63:0] d_din;
aw_rom_copy #(.FIRST(F), .LAST(L), .BASE(29'h400_0000)) dut (.*);
// the HPS's memory: commands in order, data after a latency, gaps between words
reg [28:0] cq [0:7]; reg [2:0] cw = 0, cr = 0; integer lat = 0, left = 0; reg [28:0] ra;
always @(posedge clk) begin
	s_busy <= ($random(seed) & 3) == 0; s_dready <= 0;
	if (s_rd && !s_busy) begin cq[cw] <= s_addr; cw <= cw + 1; if (s_burst != 64) bad = bad + 1; end
	if (left == 0) begin if (cw != cr) begin if (lat == 0) lat <= 20; else if (lat == 1) begin left <= 64; ra <= cq[cr]; cr <= cr + 1; lat <= 0; end else lat <= lat - 1; end end
	else if (($random(seed) & 7) != 0) begin s_dready <= 1; s_dout <= val(ra); ra <= ra + 1; left <= left - 1; end
end
// the fabric's: a write burst's address is its first beat's
reg [63:0] mem [0:4095]; reg [7:0] wl = 0; reg [28:0] wa; integer reads = 0, aw_beats = 0;
wire [28:0] wcur = wl == 0 ? d_addr : wa;
always @(posedge clk) begin
	d_busy <= ($random(seed) & 3) == 0;
	if (d_rd && d_we) bad = bad + 1;
	if (d_we && !d_busy) begin
		if (wcur[28:12] != 17'h4000) bad = bad + 1;
		if (d_be != 8'hFF) bad = bad + 1;
		mem[wcur[11:0]] <= d_din; wa <= wcur + 1; wl <= (wl == 0 ? d_burst : wl) - 1;
	end
	if (d_rd && !d_busy) begin reads = reads + 1; if (wl != 0) begin bad = bad + 1; $display("a read inside a write burst"); end end
end
// the arbiter: bursts of 1 to 16 into words 0x800 and up, reads between them; a command stays until taken
reg on = 1; integer w = 0, k; reg [28:0] base = 29'h400_0800;
initial begin
	@(negedge rst);
	while (on || w < 40) begin
		repeat ($random(seed) & 31) @(negedge clk);
		if ($random(seed) & 1) begin a_rd = 1; a_addr = 29'h400_0000; a_burst = 8; #4 while (a_busy) begin @(negedge clk); #4; end @(negedge clk); a_rd = 0; end
		else begin
			a_burst = 1 + ($random(seed) & 15); a_addr = base; base = 29'h400_0800 | ((base + a_burst) & 29'h7FF); w = w + 1;
			for (k = 0; k < a_burst; k = k + 1) begin
				if (($random(seed) & 7) == 0) begin a_we = 0; repeat (3) @(negedge clk); end   // a gap inside a burst
				a_we = 1; a_din = val(a_addr + k); #4 while (a_busy) begin @(negedge clk); #4; end @(negedge clk);
			end
			a_we = 0;
		end
	end
end
task check(input integer lo, input integer hi); for (i = lo; i < hi; i = i + 1) if (mem[i] !== val(29'h400_0000 + i)) begin bad = bad + 1; if (bad < 6) $display("word %h is %h", i, mem[i]); end endtask
initial begin
	if (!$value$plusargs("seed=%d", seed)) seed = 1;
	for (i = 0; i < 4096; i = i + 1) mem[i] = 0;
	repeat (5) @(negedge clk); rst = 0;
	repeat (3) @(negedge clk); start = 1; @(negedge clk); start = 0;
	if (!busy) bad = bad + 1;
	// a new download in the middle, then the whole image again
	repeat (900) @(negedge clk); stop = 1; repeat (5) @(negedge clk); stop = 0;
	wait (!busy);
	for (i = 0; i < 2048; i = i + 1) mem[i] = 0;
	@(negedge clk); start = 1; @(negedge clk); start = 0;
	wait (!busy); @(negedge clk);
	check(F, L);
	for (i = 0; i < F; i = i + 1) if (mem[i] !== 0) bad = bad + 1;
	for (i = L; i < 2048; i = i + 1) if (mem[i] !== 0) bad = bad + 1;
	on = 0; repeat (3000) @(negedge clk);
	check(12'h800, 12'h900);
	if (bad) $display("FAIL %0d", bad); else $display("PASS copy: 960 words after an aborted run, %0d bursts and %0d reads of the machine's between them", w, reads);
	$finish;
end
initial begin #5000000 $display("FAIL: no end"); $finish; end
endmodule
