// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/setadowntown_ram.sh: the RAM of the two CPUs in its DE25 form (dt_shared_ram) beside the DE10's text on a stand-in for altsyncram,
// and the ROM loader's way to the DDR (seta_ldr_ddr) with an echo of the address, long waits and the rotator's writes on the same port.
`timescale 1ns/1ps
module setadowntown_ram_tb;
reg clk = 0, clk_v = 0; always #5 clk = ~clk; always @(posedge clk) clk_v = ~clk_v;
integer seed = 11, wrong = 0, n, k; reg [31:0] x;
integer reads = 0, lds = 0, rots = 0;

// the shared RAM: both ports read all the time and write at random, on one clock and to one place as often as chance gives it. No third
// write follows two at once on the next clock but one of a single port: the CPUs write far more seldom
reg awe = 0, bwe = 0, dbl = 0, over = 0; reg [10:0] aa = 0, ba = 0; reg [7:0] ad = 0, bd = 0; wire [7:0] qa, qb, ra, rb;
integer both = 0, same = 0;
downtown_shared_ram      a(.clk(clk), .a_addr(aa), .b_addr(ba), .a_data(ad), .b_data(bd), .a_we(awe), .b_we(bwe), .a_q(qa), .b_q(qb));
downtown_shared_ram_de10 b(.clk(clk), .a_addr(aa), .b_addr(ba), .a_data(ad), .b_data(bd), .a_we(awe), .b_we(bwe), .a_q(ra), .b_q(rb));

// the loader and the DDR
reg active = 0, lreq = 0, dbusy = 0, dready = 0; reg [27:0] laddr = 0; wire lbusy, lvalid, on, rd; wire [63:0] lq; reg [63:0] dout = 0; wire [28:0] dad;
reg rwe = 0, was = 0; integer wait_ = 0, k_ = 0, got = 0; reg pend = 0; reg [28:0] pad;
seta_ldr_ddr l(.clk(clk), .clk_v(clk_v), .active(active), .req(lreq), .addr(laddr), .busy(lbusy), .valid(lvalid), .rdata(lq), .on(on), .other_we(rwe),
	.DDRAM_BUSY(dbusy), .DDRAM_ADDR(dad), .DDRAM_RD(rd), .DDRAM_DOUT(dout), .DDRAM_DOUT_READY(dready));
always @(posedge clk_v) begin : ddr
	reg [31:0] y; y = $random(seed);
	dready <= 0; dbusy <= y[1:0] == 0;
	if (was && !rwe && !on) begin wrong = wrong + 1; $display("  a held write withdrawn"); end
	if (was && on) begin wrong = wrong + 1; if (wrong < 9) $display("  the port taken from a held write at %0t", $time); end
	was <= rwe && dbusy && !on;
	if (rwe && !dbusy && !on) begin rwe <= 0; rots = rots + 1; end else if (!rwe) rwe <= y[4:2] == 0;
	if (rd && !on) begin wrong = wrong + 1; $display("  a read without the port"); end
	if (rd && !dbusy) begin if (pend) begin wrong = wrong + 1; $display("  two reads at once"); end pend <= 1; pad <= dad; wait_ <= 3 + y[9:5]; end
	else if (pend) begin if (wait_ == 0) begin pend <= 0; dready <= 1; dout <= {~pad, 6'h15, pad}; end else wait_ <= wait_ - 1; end
end
task bad(input [8*40:1] s); begin wrong = wrong + 1; if (wrong < 9) $display("  %0s at %0t", s, $time); end endtask

initial begin
	for (n = 0; n < 2048; n = n + 1) begin a.ram.ma[n] = 0; a.ram.mb[n] = 0; end
	#1;
	fork
	begin
		for (n = 0; n < 300000; n = n + 1) begin
			@(posedge clk); #1; x = $random(seed);
			if (qa !== ra) bad("the shared RAM, port A"); if (qb !== rb) bad("the shared RAM, port B"); reads = reads + 1;
			dbl = awe && bwe && aa != ba; over = dbl || (over && (awe || bwe));
			awe = x[1:0] == 0; bwe = x[3:2] == 0; if (over && awe && bwe) awe = 0;
			aa = {x[4] ? 8'd3 : x[14:7], x[17:15]}; ba = {x[5] ? 8'd3 : x[25:18], x[28:26]}; ad = $random(seed); bd = $random(seed);
			if (awe && bwe) begin both = both + 1; if (aa == ba) same = same + 1; end
		end
		awe = 0; bwe = 0; repeat (3) @(posedge clk);
		for (n = 0; n < 2048; n = n + 1) if (a.ram.ma[n] !== b.ram.mem[n] || a.ram.mb[n] !== b.ram.mem[n]) bad("the shared RAM at the end");
		if (a.ram.lost) bad("lost set");
	end
	begin : ldr integer i; reg bz; reg [63:0] want;
		repeat (60) begin
			repeat (200 + ($random(seed) & 7)) @(posedge clk); #1 active = 1;
			for (i = 0; i < 50; i = i + 1) begin
				lreq = 1; laddr = {25'(i * 12345), 3'd0};
				bz = 1; while (bz) begin bz = lbusy; @(posedge clk); #1; end
				lreq = 0; want = {~{4'd3, laddr[27:3]}, 6'h15, 4'd3, laddr[27:3]};
				while (!lvalid) begin @(posedge clk); #1; end
				if (lq !== want) bad("the loader's word"); lds = lds + 1;
				@(posedge clk); #1;
			end
			active = 0; repeat (20) @(posedge clk); if (on) bad("the port not given back");
		end
	end
	join
	$display("%0d clocks of the shared RAM, both sides wrote on %0d of them, one place on %0d, %0d loader reads, %0d rotator writes between them, %0d wrong", reads, both, same, lds, rots, wrong);
	if (wrong == 0 && both > 9000 && same > 300 && lds == 3000 && rots > 100) $display("PASS setadowntown_ram"); else $display("FAIL setadowntown_ram");
	$finish;
end
initial begin #20000000 $display("FAIL setadowntown_ram: no end"); $finish; end
endmodule
