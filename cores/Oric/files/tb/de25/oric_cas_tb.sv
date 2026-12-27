// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/cas_sig_gen.v: upstream's text (module cas_ref, asynchronous load) against the DE25-Nano's, outputs compared in every clock.
`timescale 1ns/1ns
module oric_cas_tb;
parameter N = 3_000_000, PSTART = 5000, PRESET = 10000;   // start one clock in PSTART after the start, reset one in PRESET
reg clk = 0, reset = 1, start = 0, gap = 0;
reg [7:0] din = 0;
wire done_r, dout_r, done_d, dout_d;
cas_ref     a(.clk(clk), .reset(reset), .start(start), .gap(gap), .din(din), .done(done_r), .dout(dout_r));
cas_sig_gen b(.clk(clk), .reset(reset), .start(start), .gap(gap), .din(din), .done(done_d), .dout(dout_d));
always #5 clk = ~clk;
integer n = 0, bad = 0, bytes = 0;
reg od = 0;
always @(posedge clk) begin                   // registers of cassette.v: start lasts one clock
	reset <= n < 4 ? 1'b1 : reset ? $urandom % 2 : ($urandom % PRESET == 0);
	if (start) start <= 0;
	else if ($urandom % (done_r ? 3 : PSTART) == 0) begin
		start <= 1; gap <= $urandom % 7 == 0; din <= $urandom;
	end
	n <= n + 1;
end
always @(negedge clk) if (n > 2) begin
	if (done_r !== done_d || dout_r !== dout_d) begin
		bad = bad + 1;
		if (bad < 5) $display("FAIL clock %0d: done %b %b, dout %b %b", n, done_r, done_d, dout_r, dout_d);
	end
	if (done_r && !od) bytes = bytes + 1;
	od = done_r;
	if (n >= N) begin
		if (bad == 0 && bytes >= 10) $display("PASS %0d clocks, %0d bytes or gaps", n, bytes);
		else $display("FAIL %0d differences, %0d bytes", bad, bytes);
		$finish;
	end
end
endmodule
