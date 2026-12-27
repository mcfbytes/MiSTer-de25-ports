// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/rtc.v as the DE25-Nano builds it beside upstream's text (module o_rtc, made by mac_rtc.sh) on the same pins: random
// serial commands, plain and extended, reads and writes, cut short now and then; image loads (in reset) and saves (at any
// time). Compared on every clock: dat_o, guest_wr, and host_dout but for the clock after a load's write. Run by mac_rtc.sh.
`timescale 1ns/1ps

module tb;
reg clk = 0; always #16 clk = ~clk;
reg reset = 1, cs_n = 1, ck = 0, dat = 0, hwe = 0, hwe_q = 0;
reg [7:0] ha = 0, hd = 0;
wire dn, d0, gn, g0; wire [7:0] qn, q0;
rtc   n (.clk(clk), .reset(reset), .timestamp(33'd1700000000), ._cs(cs_n), .ck(ck), .dat_i(dat), .dat_o(dn), .host_we(hwe),
	.host_addr(ha), .host_din(hd), .host_dout(qn), .guest_wr(gn));
o_rtc o (.clk(clk), .reset(reset), .timestamp(33'd1700000000), ._cs(cs_n), .ck(ck), .dat_i(dat), .dat_o(d0), .host_we(hwe),
	.host_addr(ha), .host_din(hd), .host_dout(q0), .guest_wr(g0));

integer bad = 0, rd = 0, wr = 0, ones = 0, host = 0, xs = 0, i, k, go = 0;
always @(posedge clk) begin
	hwe_q <= hwe;
	if(go) begin
		if(dn !== d0 || gn !== g0 || (!hwe_q && qn !== q0)) begin
			bad = bad + 1; if(bad < 6) $display("differs at %0t: dat_o %b %b, host_dout %h %h", $time, dn, d0, qn, q0);
		end
		if(^{d0, q0} === 1'bx) xs = xs + 1;
		if(g0) wr = wr + 1;
		if(!hwe_q) host = host + 1;
	end
end

reg [7:0] got;
integer half;
task bits(input [7:0] v, input integer n); integer j; begin
	for(j = 0; j < n; j = j + 1) begin
		dat = v[7 - j]; repeat(half) @(posedge clk); #1 ck = 1; repeat(half) @(posedge clk); #1 ck = 0;
	end
end endtask
task get; integer j; begin
	for(j = 0; j < 8; j = j + 1) begin
		repeat(half) @(posedge clk); #1 got[7 - j] = d0; ck = 1; repeat(half) @(posedge clk); #1 ck = 0;
	end
	rd = rd + 1; if(got != 0) ones = ones + 1;
end endtask
reg [7:0] c, a;
reg r;
initial begin
	repeat(5) @(posedge clk); #1 go = 1;
	// the table of defaults through the image port, then the image of a drive with other contents
	for(i = 0; i < 256; i = i + 1) begin ha = i; repeat(2) @(posedge clk); #1; end
	repeat(4) @(posedge clk); #1 reset = 0;
	for(k = 0; k < 6000; k = k + 1) begin
		half = 4 + ($random & 15);
		cs_n = 0; repeat(4) @(posedge clk); #1;
		r = $random; a = $random;
		case($random & 3)
			0: c = {r, 2'b00, a[2:0], 2'b01};                  // seconds
			1: c = {r, 1'b1, a[3:0], 2'b01};                   // the 16 bytes, some of them the extended form
			2: c = {r, 3'b010, a[1:0], 2'b01};                 // the 4 bytes
			3: c = {r, 4'b0111, a[7:5]};
		endcase
		if(($random & 31) == 0) bits(c, $random & 7);
		else begin
			bits(c, 8);
			if(c[6:3] == 4'b0111) bits({1'b0, a[4:0], 2'b00}, 8);
			if(c[7]) get; else bits($random, ($random & 31) ? 8 : 5);
		end
		@(posedge clk); #1 cs_n = 1; ha = $random; repeat(3 + ($random & 7)) @(posedge clk); #1;
		if(($random & 1023) == 0) begin                       // a PRAM image: the Mac is in reset meanwhile
			reset = 1; @(posedge clk); #1;
			for(i = 0; i < 256; i = i + 1) begin ha = i; hd = $random; hwe = 1; @(posedge clk); #1 hwe = 0; repeat($random & 3) @(posedge clk); #1; end
			reset = 0; @(posedge clk); #1;
		end
	end
	$display("serial reads %0d (%0d not 0), writes %0d, clocks compared on the image port %0d, differ %0d, undefined %0d", rd, ones, wr, host, bad, xs);
	if(bad == 0 && xs == 0 && rd > 2000 && ones > 1000 && wr > 1000) $display("PASS"); else $display("FAIL");
	$finish(0);
end
endmodule
