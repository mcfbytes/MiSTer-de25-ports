// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/x68k_ram.sh: x68k_tdp_half and x68k_gvram_lane against plain two-clock memories written as altsyncram
// behaves: each port reads its address at its own clock's edge. What altsyncram leaves undefined is not compared.
`timescale 1ns/1ps
module x68k_ram_tb;
parameter N    = 200000;
parameter SEED = 1;
localparam AW = 6;                     // few words, so that the ports meet often

reg clk_f = 0, clk_h = 0;
initial forever begin clk_f = 1; clk_h = ~clk_h; #6.25 clk_f = 0; #6.25; end

integer s = SEED, checks = 0, fails = 0, mids = 0, n = 0, i;
reg [AW-1:0] af = 0, ah = 0, gf = 0, gh = 0;
reg    [7:0] df = 0, dh = 0, gd = 0;
reg          wf = 0, wh = 0, gw = 0;
reg    [1:0] ge = 0;
wire   [7:0] qf, qh, gqf, gqh;

x68k_tdp_half #(.AW(AW), .DW(8)) dut(.clk_f(clk_f), .addr_f(af), .d_f(df), .we_f(wf), .q_f(qf), .clk_h(clk_h), .addr_h(ah), .d_h(dh),
	.we_h(wh), .q_h(qh));
x68k_gvram_lane #(.AW(AW)) lane(.clk_f(clk_f), .addr_f(gf), .q_f(gqf), .clk_h(clk_h), .addr_h(gh), .d_h(gd), .we_h(gw), .ne_h(ge),
	.q_h(gqh));

reg [7:0] m [0:2**AW-1], g [0:2**AW-1];
reg [7:0] xf, xh, xgf, xgh;            // the expected outputs
reg       kf = 0, kh = 0, kgf = 0, kgh = 0;   // 0: undefined, not compared
reg       part = 0;                    // a nibble write lands at the edge between
reg [AW-1:0] pa = 0;
initial for (i = 0; i < 2**AW; i = i + 1) begin   // a block RAM powers up as 0
	m[i] = 0; g[i] = 0; dut.half_ram.mem[i] = 0; lane.half_ram.mem[i] = 0;
end

task check(input [7:0] q, input [7:0] x, input k, input [8*6-1:0] what);
	if (k) begin
		checks = checks + 1;
		if (q !== x) begin fails = fails + 1; if (fails < 10) $display("%0t %0s: %h, expected %h", $time, what, q, x); end
	end
endtask

wire h_edge = clk_h;                   // clk_h has just risen when clk_f rises
always @(posedge clk_f) begin
	#0.1;
	// port f, every edge; port h, its own edges. A read of a word the other port writes at that edge is undefined.
	xf <= wf ? df : m[af];
	kf <= !(h_edge && wh && ah == af);
	xgf <= g[gf];
	kgf <= !(h_edge && gw && |ge && gh == gf) && !(!h_edge && part && pa == gf);
	if (h_edge) begin
		xh  <= wh ? dh : m[ah];
		kh  <= !(wf && af == ah);
		xgh <= g[gh];
		kgh <= !(gw && |ge);           // a writing port's own output is not used by the core
		if (wh && !(wf && af == ah)) m[ah] = dh;
		if (gw) begin if (ge[1]) g[gh][7:4] = gd[7:4]; if (ge[0]) g[gh][3:0] = gd[3:0]; end
	end
	else if (wf && af == ah) begin     // altsyncram keeps the old word; the DUT is undefined for this half: counted
		kh <= 0;
		mids = mids + 1;
	end
	part = h_edge && gw && (ge[1] ^ ge[0]); pa = gh;
	if (wf) m[af] = df;
	#1;
	check(qf, xf, kf, "tdp f"); check(qh, xh, kh, "tdp h"); check(gqf, xgf, kgf, "gv f"); check(gqh, xgh, kgh, "gv h");
	// new inputs: port f's after every edge, port h's after clk_h's
	af = $random(s); df = $random(s); wf = ($random(s) & 3) == 0; gf = $random(s);
	if (h_edge) begin
		ah = $random(s); dh = $random(s); wh = ($random(s) & 3) == 0;
		gh = $random(s); gd = $random(s); gw = $random(s); ge = $random(s);
	end
	// no two writes to one word at one edge: undefined on both boards
	if (wf && wh && af == ah) wf = 0;
	n = n + 1;
	if (n == 4) begin checks = 0; fails = 0; end   // the phase flag settles
	if (n == N) begin
		$display("%0s: x68k_ram, seed %0d, %0d checks, %0d failures, %0d writes under a held address (not compared)",
			(fails == 0 && checks > N && mids > 0) ? "PASS" : "FAIL", SEED, checks, fails, mids);
		$finish;
	end
end
endmodule
