// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/m2crypt.sv's DE25 text beside the DE10's: random keys, subkeys, addresses and ciphered words, every output every clock
`timescale 1ns/1ps
module aw_crypt_tb;
logic clk = 0, rst = 1, set_lo = 0, set_hi = 0, set_sub = 0, rd = 0, ack = 0;
logic [31:0] key = 0; logic [15:0] wdata = 0, fd = 0;
wire a_done, b_done, a_req, b_req; wire [15:0] a_d, b_d; wire [31:0] a_a, b_a;
m2crypt     a(.clk, .rst, .key, .set_lo, .set_hi, .set_sub, .wdata, .rd, .rd_done(a_done), .rd_data(a_d), .f_req(a_req), .f_addr(a_a), .f_ack(ack), .f_data(fd));
m2crypt_ref b(.clk, .rst, .key, .set_lo, .set_hi, .set_sub, .wdata, .rd, .rd_done(b_done), .rd_data(b_d), .f_req(b_req), .f_addr(b_a), .f_ack(ack), .f_data(fd));
always #5 clk = ~clk;
int bad = 0, words = 0, clocks = 0, comp = 0;
always @(posedge clk) begin
	clocks++;
	if ({a_done, a_req} !== {b_done, b_req} || (b_done && a_d !== b_d) || (b_req && a_a !== b_a)) bad++;
	ack <= b_req && !ack && $urandom_range(3) == 0; fd <= $urandom;
end
task pulse(input int s, input logic [15:0] v); wdata <= v; {set_sub, set_hi, set_lo} <= 3'(1 << s); @(posedge clk); {set_sub, set_hi, set_lo} <= 3'd0; @(posedge clk); endtask
initial begin
	repeat (4) @(posedge clk); rst <= 0;
	for (int t = 0; t < 150; t++) begin
		if (t % 10 == 9) begin rst <= 1; repeat (3) @(posedge clk); rst <= 0; end
		key <= $urandom; pulse(2, 16'($urandom)); pulse(0, 16'($urandom)); pulse(1, 16'($urandom));
		for (int w = 0; w < 700; w++) begin
			rd <= 1; @(posedge clk); rd <= 0;
			for (int k = 0; k < 60000; k++) begin @(posedge clk); if (b_done) break; end
			words++; if (w == 3) comp += int'(b.hdr[17]);
			repeat ($urandom_range(3)) @(posedge clk);
		end
	end
	$display("%s crypt: %0d words, %0d clocks, %0d of 150 streams compressed, %0d differ", bad || words != 105000 || comp < 20 ? "FAIL" : "PASS", words, clocks, comp, bad);
	$finish;
end
endmodule
