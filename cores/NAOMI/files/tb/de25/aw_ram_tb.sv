// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl's RAM forms beside the text they stand for, random traffic on a few addresses so that collisions are common
`timescale 1ns/1ps
`default_nettype none
module aw_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer n = 0, bad = 0, hit = 0, seed;
// marks
reg we; reg [14:0] wa, ra; reg wd; wire q; reg m [0:32767]; reg mq = 0;
aw_a5_marks #(.AW(15)) dut (.clk(clk), .we(we), .wa(wa), .wd(wd), .ra(ra), .q(q));
integer i; initial for (i = 0; i < 32768; i = i + 1) m[i] = 0;
always @(posedge clk) begin mq <= m[ra]; if (we) m[wa] <= wd; end
function [14:0] pick(input integer r); pick = {r[20:16] == 0 ? r[15:9] : 7'd3, 2'd0, r[8:7], r[3:0]}; endfunction
initial begin
	if (!$value$plusargs("seed=%d", seed)) seed = 1;
	we = 0; wa = 0; ra = 0; wd = 0;
	repeat (400000) begin
		@(negedge clk);
		if (q !== mq) begin bad = bad + 1; if (bad < 5) $display("marks differ at %0t: %b, wanted %b", $time, q, mq); end
		if (we && wa == ra) hit = hit + 1;
		we = $random(seed) & 1; wd = $random(seed); wa = pick($random(seed)); ra = pick($random(seed));
		n = n + 1;
	end
	for (i = 0; i < 32768; i = i + 1) begin
		@(negedge clk); we = 0; ra = i;
		@(posedge clk); #1 if (q !== m[i]) bad = bad + 1;
	end
	if (bad) $display("FAIL %0d wrong", bad); else $display("PASS marks: %0d clocks, %0d reads of the word being written, all 32768 bits read back", n, hit);
	$finish;
end
endmodule
