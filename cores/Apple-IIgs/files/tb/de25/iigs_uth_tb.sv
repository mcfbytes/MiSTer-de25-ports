// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/uthernet2.sv against upstream's text (uthernet2_ref), each on a DDR port of its own with the same random BUSY and latency.
// Phase 1: card on, random accesses, soft resets and core resets: every output on every clock. Phase 2: no card: not one
// request, whatever the CPU does. Phase 3: the card comes: WPTR, GEN and MAGIC in upstream's order, then phase 1 again.
`timescale 1ps/1ps
module iigs_uth_tb;
bit clk = 0; always #35000 clk = ~clk;
logic reset = 1, enable = 1, sel = 0, we = 0, cycle_end = 0, busy = 0;
logic [1:0] ra = 0; logic [7:0] din = 0;
wire [7:0] do0, do1, be0, be1, bc0, bc1; wire st0, st1, rd0, rd1, we0, we1;
wire [28:0] a0, a1; wire [63:0] d0, d1;
logic [63:0] q0 = 0, q1 = 0; logic v0 = 0, v1 = 0;
uthernet2 dut (.clk, .reset, .enable, .sel, .reg_a(ra), .we, .din, .dout(do0), .cycle_end(cycle_end & ~st0), .stall(st0), .DDRAM_BUSY(busy),
	.DDRAM_BURSTCNT(bc0), .DDRAM_ADDR(a0), .DDRAM_DOUT(q0), .DDRAM_DOUT_READY(v0), .DDRAM_RD(rd0), .DDRAM_DIN(d0), .DDRAM_BE(be0), .DDRAM_WE(we0));
uthernet2_ref rf (.clk, .reset, .enable, .sel, .reg_a(ra), .we, .din, .dout(do1), .cycle_end(cycle_end & ~st1), .stall(st1), .DDRAM_BUSY(busy),
	.DDRAM_BURSTCNT(bc1), .DDRAM_ADDR(a1), .DDRAM_DOUT(q1), .DDRAM_DOUT_READY(v1), .DDRAM_RD(rd1), .DDRAM_DIN(d1), .DDRAM_BE(be1), .DDRAM_WE(we1));
int errors = 0, writes = 0, reads = 0, rings = 0, inits = 0, stalls = 0;
function automatic void err(string s); errors++; if (errors <= 8) $display("FAIL %s at %0t ps", s, $time); endfunction

// one memory a port: 32 KB window, control words, ring; an answer after a random time that both share
logic [63:0] m0 [0:8191], m1 [0:8191]; int lat = 0, t0 = -1, t1 = -1; logic [12:0] r0 = 0, r1 = 0;
initial for (int i = 0; i < 8192; i++) begin m0[i] = {8{8'(i * 7)}}; m1[i] = m0[i]; end
bit lock = 0, nocard = 0;
int seq = 0;                             // the words seen since the card came: WPTR, GEN, MAGIC
always @(posedge clk) begin
	automatic int l = 3 + int'($urandom % 40);
	v0 <= 0; v1 <= 0;
	if (we0 && !busy) begin
		for (int b = 0; b < 8; b++) if (be0[b]) m0[a0[12:0]][b*8 +: 8] <= d0[b*8 +: 8];
		writes++;
		if (a0[12:0] >= 13'h1100) begin rings++; m0[13'h1003] <= {32'd0, d0[63:32] + 32'd1}; end    // Main answers the doorbell
		if (a0[12:0] == 13'h1000) inits++;
		if (seq == 0 && a0[12:0] == 13'h1002 && d0 == 0) seq <= 1;
		if (seq == 1 && a0[12:0] == 13'h1001) seq <= 2;
		if (seq == 2 && a0[12:0] == 13'h1000 && d0 == 64'h3145325553474949) seq <= 3;
	end
	if (we1 && !busy) begin
		for (int b = 0; b < 8; b++) if (be1[b]) m1[a1[12:0]][b*8 +: 8] <= d1[b*8 +: 8];
		if (a1[12:0] >= 13'h1100) m1[13'h1003] <= {32'd0, d1[63:32] + 32'd1};
	end
	if (rd0 && !busy) begin t0 <= l; r0 <= a0[12:0]; reads++; end else if (t0 > 0) t0 <= t0 - 1; else if (t0 == 0) begin v0 <= 1; q0 <= m0[r0]; t0 <= -1; end
	if (rd1 && !busy) begin t1 <= l; r1 <= a1[12:0]; end else if (t1 > 0) t1 <= t1 - 1; else if (t1 == 0) begin v1 <= 1; q1 <= m1[r1]; t1 <= -1; end
end
always @(negedge clk) begin
	if (st0) stalls++;
	if (nocard && (rd0 || we0)) err("a request without a card");
	if (lock && ({do0, st0, rd0, we0, bc0} !== {do1, st1, rd1, we1, bc1})) err("an answer or a strobe is not upstream's");
	if (lock && (rd0 || we0) && (a0 !== a1 || (we0 && {d0, be0} !== {d1, be1}))) err("a request is not upstream's");
end
// a CPU cycle of 8 clocks or more, longer while the card stalls
task automatic cyc(input logic s, input logic [1:0] a, input logic w, input logic [7:0] d);
	@(negedge clk) sel = s; ra = a; we = w; din = d;
	repeat (6) begin @(negedge clk) busy = $urandom % 3 == 0; end
	cycle_end = 1; #1000;
	while (st0 || (lock && st1)) begin @(negedge clk) busy = $urandom % 3 == 0; #1000; end
	@(negedge clk) cycle_end = 0; sel = 0;
endtask
task automatic traffic(input int n);
	repeat (n) begin
		automatic int k = $urandom % 40;
		if (k == 0) cyc(1, 1, 1, 8'($urandom % 4 == 0 ? 0 : 8'h5F));                         // pointer near the wrap at $6000
		else if (k == 1) cyc(1, 2, 1, 8'(8'hF8 + $urandom % 8));
		else if (k == 2) cyc(1, 0, 1, 8'h03);
		else if (k == 3) cyc(1, 1, 1, 8'(4 + $urandom % 4));                                 // socket registers
		else if (k == 4) cyc(1, 2, 1, 8'(1 + $urandom % 2));
		else if (k == 5 && $urandom % 6 == 0) cyc(1, 0, 1, 8'h80);                           // soft reset
		else if (k < 18) cyc(1, 3, 1, 8'($urandom));
		else if (k < 34) cyc(1, 3, 0, 0);
		else cyc(k < 37, 2'($urandom), 0, 0);
	end
endtask
initial begin
	repeat (5) @(negedge clk); reset = 0; lock = 1;
	repeat (6) begin
		traffic(4000);
		busy = 0; repeat (60) @(negedge clk);
		lock = 0; reset = 1; repeat (3) @(negedge clk); reset = 0; lock = 1;
	end
	busy = 0; repeat (200) @(negedge clk);
	if (writes < 5000 || reads < 1500 || rings < 200 || inits < 6 || stalls < 5000) err("too little traffic");
	$display("card on: %0d writes, %0d reads, %0d doorbells, %0d starts, %0d stalled clocks", writes, reads, rings, inits, stalls);
	lock = 0; reset = 1; enable = 0; repeat (3) @(negedge clk); nocard = 1; reset = 0;
	traffic(3000);
	busy = 0; repeat (100) @(negedge clk);
	seq = 0; nocard = 0; enable = 1; repeat (100) @(negedge clk);
	if (seq != 3) err("the words did not come, in order, with the card");
	reset = 1; repeat (3) @(negedge clk); for (int i = 0; i < 8192; i++) m1[i] = m0[i]; reset = 0; repeat (3) @(negedge clk);
	traffic(1000);
	$display("%s: uthernet2, errors %0d", errors == 0 ? "PASS" : "FAIL", errors);
	$finish;
end
initial begin #(64'd40000000000) $display("FAIL time limit"); $finish; end
endmodule
