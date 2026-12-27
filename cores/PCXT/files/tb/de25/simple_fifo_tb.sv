// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/simple_fifo_a5.v against rtl/common/simple_fifo.v (renamed simple_fifo_ref by simple_fifo.sh), every clock:
// empty, full, usedw always, and q whenever the word it shows has been written.
`timescale 1ns/1ps
module simple_fifo_tb;
	reg clk = 1'b0;
	always #5 clk = ~clk;

	int n = 200000, bad = 0;
	initial void'($value$plusargs("n=%d", n));

	// 8 x 1024 is the floppy's; the small one meets full, empty and wrap-around all the time
	case_t #(.W(8),  .U(10), .SEED(1)) floppy (.clk(clk), .bad());
	case_t #(.W(8),  .U(3),  .SEED(2)) mid    (.clk(clk), .bad());
	case_t #(.W(16), .U(2),  .SEED(3)) tiny   (.clk(clk), .bad());

	initial begin
		repeat (n) @(posedge clk);
		bad = floppy.bad + mid.bad + tiny.bad;
		// a bench that never reaches a corner proves nothing about it
		if (mid.c_full_rw == 0 || mid.c_empty_w == 0 || mid.c_empty_rw == 0 || mid.c_sclr_w0 == 0 ||
		    mid.c_sclr_wn == 0 || mid.c_rst_w == 0 || floppy.c_full_rw == 0) begin
			bad++;
			$display("a corner was never reached: %0d %0d %0d %0d %0d %0d %0d", mid.c_full_rw, mid.c_empty_w,
				mid.c_empty_rw, mid.c_sclr_w0, mid.c_sclr_wn, mid.c_rst_w, floppy.c_full_rw);
		end
		$display("%0d clocks, %0d q compared, %0d mismatches", n, floppy.c_q + mid.c_q + tiny.c_q, bad);
		if (bad == 0) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule

module case_t #(parameter W = 8, U = 10, SEED = 1) (input wire clk, output int bad);
	reg rst_n = 1'b0, sclr = 1'b0, rdreq = 1'b0, wrreq = 1'b0;
	reg [W-1:0] data = '0;
	wire e0, f0, e1, f1;
	wire [W-1:0] q0, q1;
	wire [U-1:0] u0, u1;
	simple_fifo_ref #(.width(W), .widthu(U)) r (.clk(clk), .rst_n(rst_n), .sclr(sclr), .rdreq(rdreq), .wrreq(wrreq),
		.data(data), .empty(e0), .full(f0), .q(q0), .usedw(u0));
	simple_fifo     #(.width(W), .widthu(U)) d (.clk(clk), .rst_n(rst_n), .sclr(sclr), .rdreq(rdreq), .wrreq(wrreq),
		.data(data), .empty(e1), .full(f1), .q(q1), .usedw(u1));

	int seed = SEED, mode = 0, t = 0;
	int c_q = 0, c_full_rw = 0, c_empty_w = 0, c_empty_rw = 0, c_sclr_w0 = 0, c_sclr_wn = 0, c_rst_w = 0;
	initial bad = 0;

	always @(negedge clk) begin
		t++;
		// the mix changes: fill, drain, both, stop and go
		if (($random(seed) & 1023) == 0 || (U <= 3 && ($random(seed) & 31) == 0)) mode = $random(seed) & 3;
		rst_n <= (t > 4) && (($random(seed) & 8191) != 0);
		sclr  <= (($random(seed) & (U > 3 ? 8191 : 63)) == 0);
		wrreq <= (mode == 0) ? 1'b1 : (mode == 1) ? (($random(seed) & 7) == 0) : (($random(seed) & 1) == 0);
		rdreq <= (mode == 1) ? 1'b1 : (mode == 0) ? (($random(seed) & 7) == 0) : (($random(seed) & 1) == 0);
		data  <= $random(seed);
	end

	always @(posedge clk) if (t > 6) begin
		if (e0 !== e1 || f0 !== f1 || u0 !== u1) begin
			if (bad < 10) $display("W%0d U%0d %0t: flags %b%b/%b%b usedw %0d/%0d", W, U, $time, e0, f0, e1, f1, u0, u1);
			bad++;
		end
		// q0 is x until its word has been written once
		if (^q0 !== 1'bx) begin
			c_q++;
			if (q0 !== q1) begin
				if (bad < 10) $display("W%0d U%0d %0t: q %h/%h", W, U, $time, q0, q1);
				bad++;
			end
		end
		if (f0 & rdreq & wrreq) c_full_rw++;
		if (e0 & wrreq & ~rdreq) c_empty_w++;
		if (e0 & wrreq & rdreq) c_empty_rw++;
		if (sclr & wrreq & rst_n & (r.wr_index == 0)) c_sclr_w0++;
		if (sclr & wrreq & rst_n & (r.wr_index != 0)) c_sclr_wn++;
		if (~rst_n & wrreq) c_rst_w++;
	end
endmodule
