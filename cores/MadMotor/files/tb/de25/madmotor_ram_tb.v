// SPDX-License-Identifier: GPL-3.0-or-later
// Each RAM text of the DE25 build beside the DE10 build's (modules named gold_*), on random traffic with a clock enable on port 1.
// While a port writes, the DE10 text gives it the old word and the DE25 text the new one: those clocks are not compared
`timescale 1ns/1ps
module test;
localparam AW = 5, DW = 8;
reg clk = 0; always #5 clk = ~clk;
reg [DW-1:0] d0 = 0, d1 = 0; reg [AW-1:0] a0 = 0, a1 = 0; reg w0 = 0, w1 = 0, c1 = 1; reg lw0 = 1, lw1 = 1, lc1 = 1;
wire [DW-1:0] g0, g1, n0, n1, h0, h1, m0, m1, gp, np; integer i, bad = 0, cmp = 0, skip = 0;
gold_ram_cen          #(.DW(DW), .AW(AW)) gd(.clk0(clk), .cen0(1'b1), .data0(d0), .addr0(a0), .we0(w0), .q0(g0), .clk1(clk), .cen1(1'b1), .data1(d1), .addr1(a1), .we1(w1), .q1(g1));
jtframe_dual_ram_cen  #(.DW(DW), .AW(AW)) nd(.clk0(clk), .cen0(1'b1), .data0(d0), .addr0(a0), .we0(w0), .q0(n0), .clk1(clk), .cen1(1'b1), .data1(d1), .addr1(a1), .we1(w1), .q1(n1));
gold_mram_cen         #(.DW(DW), .AW(AW)) gm(.clk0(clk), .cen0(1'b1), .data0(d0), .addr0(a0), .we0(w0), .q0(h0), .clk1(clk), .cen1(c1), .data1(d1), .addr1(a1), .we1(1'b0), .q1(h1));
madmotor_dual_ram_cen #(.DW(DW), .AW(AW)) nm(.clk0(clk), .cen0(1'b1), .data0(d0), .addr0(a0), .we0(w0), .q0(m0), .clk1(clk), .cen1(c1), .data1(d1), .addr1(a1), .we1(1'b0), .q1(m1));
gold_rpwp             #(.DW(DW), .AW(AW)) gw(.clk(clk), .rd_addr(a1), .dout(gp), .wr_addr(a0), .din(d0), .we(w0));
jtframe_rpwp_ram      #(.DW(DW), .AW(AW)) nw(.clk(clk), .rd_addr(a1), .dout(np), .wr_addr(a0), .din(d0), .we(w0));
task chk(input skp, input [DW-1:0] g, input [DW-1:0] n, input integer id);
	if (skp) skip = skip + 1; else begin cmp = cmp + 1;
		if (g !== n) begin bad = bad + 1; if (bad < 9) $display("  RAM %0d at %0t: %h, and %h in the DE10 build", id, $time, n, g); end end
endtask
initial begin
	for (i = 0; i < (1 << AW); i = i + 1) begin @(negedge clk) a0 = i; d0 = i * 7; w0 = 1; a1 = i + 3; w1 = 0; c1 = 1; end     // the same start for all
	for (i = 0; i < 200000; i = i + 1) begin
		@(posedge clk); lw0 = w0; lw1 = w1; lc1 = c1;
		@(negedge clk);
		chk(lw0, g0, n0, 0); chk(lw1, g1, n1, 1); chk(lw0, h0, m0, 2);
		// port 1 with its enable off: the port of a RAM with the enable holds its address, and shows what is written there meanwhile
		chk(!lc1, h1, m1, 3); chk(1'b0, gp, np, 4);
		a0 = $random; a1 = $random % 4 == 0 ? a0 : $random; d0 = $random; d1 = $random; w0 = $random % 3 == 0; w1 = $random % 3 == 0; c1 = $random % 4 != 0;
		if (w0 && w1 && a0 == a1) w0 = 0;      // the DE10 text's own answer to two writes to one word depends on the simulator
	end
	$display("compared %0d words, %0d wrong, %0d left out", cmp, bad, skip);
	if (bad == 0 && cmp > 700000) $display("PASS"); else $display("FAIL");
	$finish;
end
endmodule
