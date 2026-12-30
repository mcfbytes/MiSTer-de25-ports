// SPDX-License-Identifier: GPL-3.0-or-later
// aw_a5_1w2r and aw_a5_tdp2r against the arrays they stand for, on few addresses so that they collide often
`timescale 1ns/1ps
module aw_quad_tb;
reg clk = 0; always #5 clk = ~clk;
reg we = 0, re = 1, pw = 0, pr = 1; reg [9:0] wa = 0, ra0 = 0, ra1 = 0, pa = 0; reg [9:0] wd = 0; reg [31:0] pd = 0;
wire [9:0] q0, q1; wire [31:0] p0, p1;
aw_a5_1w2r  #(.W(10), .AW(10)) u_t (.clk(clk), .we(we), .wa(wa), .wd(wd), .re(re), .ra0(ra0), .ra1(ra1), .q0(q0), .q1(q1));
aw_a5_tdp2r #(.W(32), .AW(10)) u_p (.clk(clk), .we(pw), .wa(pa), .wd(pd), .re(pr), .ra0(ra0), .ra1(ra1), .q0(p0), .q1(p1));
reg [9:0] m [0:1023]; reg [31:0] p [0:1023]; reg [9:0] e0 = 0, e1 = 0; reg [31:0] g0 = 0, g1 = 0; reg lost = 0;
integer i, seed, bad = 0, same = 0, next = 0, held = 0; reg lw = 0; reg [9:0] la = 0;
function [9:0] ad(input [31:0] r); ad = r[31:29] == 0 ? r[9:0] : {r[9:8], 6'd0, r[1:0]}; endfunction
always @(posedge clk) begin
	if (we) m[wa] <= wd;
	if (re) begin e0 <= m[ra0]; e1 <= m[ra1]; end
	if (pw) p[pa] <= pd;
	if (pr) begin g0 <= p[ra0]; g1 <= p[ra1]; lost <= pw; end
	if (we && re && (wa == ra0 || wa == ra1)) same = same + 1;
	if (lw && re && (la == ra0 || la == ra1)) next = next + 1;
	if (!re) held = held + 1;
	lw <= we; la <= wa;
end
initial begin
	if (!$value$plusargs("seed=%d", seed)) seed = 1;
	for (i = 0; i < 1024; i = i + 1) begin m[i] = 0; p[i] = 0; end
	for (i = 0; i < 400000; i = i + 1) begin
		@(negedge clk);
		if (q0 !== e0 || q1 !== e1 || (!lost && (p0 !== g0 || p1 !== g1))) bad = bad + 1;
		we = $random(seed); re = ($random(seed) & 3) != 0; wa = ad($random(seed)); wd = $random(seed);
		ra0 = ad($random(seed)); ra1 = ad($random(seed)); if (i & 32) ra0 = wa; if (i & 64) ra1 = la;
		pw = ($random(seed) & 7) == 0; pr = $random(seed); pa = ad($random(seed)); pd = $random(seed);
	end
	$display("%s quad: %0d clocks, %0d differ; reads in the write's clock %0d, in the next %0d, held %0d",
		bad == 0 && same > 1000 && next > 1000 && held > 1000 ? "PASS" : "FAIL", i, bad, same, next, held); $finish;
end
endmodule
