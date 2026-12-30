// SPDX-License-Identifier: GPL-3.0-or-later
// mcr_ram_a5 beside upstream's dpram (dpram_de10) as the work RAM uses it: port a on the falling edge of the core's clock, port b
// on the rising edge, both writing. Addresses are drawn from a few words, so that the ports meet often.
`timescale 1ns/1ns
module mcr_ram_tb;
reg clk = 0; always #5 clk = ~clk;
reg we_a = 0, we_b = 0;
reg [10:0] ad_a = 0, ad_b = 0;
reg [7:0] d_a = 0, d_b = 0;
wire [7:0] qa0, qb0, qa1, qb1;
dpram_de10 #(.dwidth(8), .awidth(11)) u0(.clk_a(~clk), .we_a(we_a), .addr_a(ad_a), .d_a(d_a), .q_a(qa0), .clk_b(clk), .we_b(we_b), .addr_b(ad_b), .d_b(d_b), .q_b(qb0));
mcr_ram_a5 #(.aw(11), .dw(8), .late_b(1)) u1(.clk_a(~clk), .we_a(we_a), .addr_a(ad_a), .d_a(d_a), .q_a(qa1), .clk_b(clk), .we_b(we_b), .addr_b(ad_b), .d_b(d_b), .q_b(qb1));
integer i, bad_a = 0, bad_b = 0, n_b = 0, meet = 0;
reg we_b1 = 0;
reg [10:0] ad_b_1 = 0;
initial begin
	for (i = 0; i < 2048; i = i + 1) u1.ram.mem[i] = 0;
	for (i = 0; i < 400000; i = i + 1) begin
		@(posedge clk); #2;
		// port b's read in the cycle that just ended, when it neither wrote there nor was writing late
		if (i > 4 && !we_b && !we_b1) begin n_b = n_b + 1; if (qb0 !== qb1) bad_b = bad_b + 1; end
		we_b1 = we_b;
		we_a <= $urandom_range(2) == 0; ad_a <= $urandom_range(7); d_a <= $urandom;
		we_b <= $urandom_range(5) == 0; ad_b <= $urandom_range(7); d_b <= $urandom;
		@(negedge clk); #2;
		if (we_b1 && ad_a == ad_b_1) meet = meet + 1;
		ad_b_1 = ad_b;
		if (i > 4 && qa0 !== qa1) bad_a = bad_a + 1;
	end
	$display("%s: mcr_ram, port a %0d and port b %0d clocks differ (%0d met, %0d reads of port b)", (bad_a == 0 && bad_b == 0 && meet > 1000 && n_b > 1000) ? "PASS" : "FAIL", bad_a, bad_b, meet, n_b);
	$finish;
end
endmodule
