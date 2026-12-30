// SPDX-License-Identifier: GPL-3.0-or-later
// How late can the sprite fetch (ch2) be? GA22 asks at most once in four 13.33 MHz enables (36 clocks of the
// 120 MHz controller) and the line buffer takes the word 30 clocks after the request: it has to be in ch2_dout
// by clock 29, or the DE25 draws it one 40 MHz clock later (by 32), rtl/ga22.sv. The other channels ask again as soon as they are served; the refresh input follows GA22.
// Only the controller's timing is measured; no chip is connected (irem_sdram.sh checks the data).
`timescale 1ns/1ps
`define RUN(S, MOD) \
reg req1``S=0, req2``S=0, req3``S=0, req4``S=0; reg [24:1] a``S = 0; \
wire rdy1``S, rdy2``S, rdy3``S, rdy4``S; \
MOD u``S (.init(init), .clk(clk), .doRefresh(refr), .ch1_addr(a``S), .ch1_req(req1``S), .ch1_ready(rdy1``S), \
	.ch2_addr(a``S), .ch2_req(req2``S), .ch2_ready(rdy2``S), .ch3_addr(a``S), .ch3_din(16'd0), .ch3_be(2'b11), \
	.ch3_rnw(1'b1), .ch3_req(req3``S), .ch3_ready(rdy3``S), .ch4_addr(a``S), .ch4_req(req4``S), .ch4_ready(rdy4``S)); \
reg run1``S=0, run3``S=0, run4``S=0; integer t``S=0, max``S=0, late``S=0, later``S=0, gone``S=0, other``S=0, n``S=0; reg wait``S=0; \
always @(posedge clk) if (go) begin \
	req1``S <= 0; req3``S <= 0; req4``S <= 0; req2``S <= (ph < 3) & use2; a``S <= $urandom; \
	other``S = other``S + rdy1``S + rdy3``S + rdy4``S; \
	if (rdy1``S) run1``S <= 0; if (rdy3``S) run3``S <= 0; if (rdy4``S) run4``S <= 0; \
	if (!run1``S && $urandom % GAP == 0) begin req1``S <= 1; run1``S <= 1; end \
	if (!run3``S && $urandom % GAP == 0) begin req3``S <= 1; run3``S <= 1; end \
	if (!run4``S && $urandom % GAP == 0) begin req4``S <= 1; run4``S <= 1; end \
	if (ph == 0 && use2) begin wait``S <= 1; t``S <= 0; end else if (wait``S) begin \
		t``S <= t``S + 1; \
		if (rdy2``S) begin wait``S <= 0; n``S = n``S + 1; if (t``S > max``S) max``S = t``S; if (t``S > 29) late``S = late``S + 1; if (t``S > 32) later``S = later``S + 1; end \
		if (t``S >= 35) gone``S = gone``S + 1; \
	end \
end

module irem_deadline_tb;
	parameter integer GAP = 2, N = 100000;
	reg clk = 0; always #4.166 clk = ~clk;
	reg init = 1, go = 0;
	integer ph = 0;          // clock within the 36 of one object word
	reg use2 = 0, inv = 0, refr = 0;
	always @(posedge clk) begin
		ph <= (ph == 35) ? 0 : ph + 1;
		if (ph == 35) begin use2 <= $urandom % 8 != 0; end
		// sdr_refresh: set with the enable of count 2 (and of count 1 when the object is not visible)
		if (ph == 9) refr <= 1; else if (ph == 18) refr <= 0; else if (ph == 0) refr <= !use2;
	end
	`RUN(x, sdram)
	`RUN(y, sdram_de10)
	initial begin
		repeat (20) @(posedge clk); init = 0;
		#140000000; go = 1;
		repeat (36 * N) @(posedge clk);
		$display("DE25: %0d sprite fetches, latest at clock %0d; %0d after clock 29, %0d after 32, %0d unanswered at 35; %0d others served", nx, maxx, latex, laterx, gonex, otherx);
		$display("DE10: %0d sprite fetches, latest at clock %0d; %0d after clock 29, %0d after 32, %0d unanswered at 35; %0d others served", ny, maxy, latey, latery, goney, othery);
		// the pass is the sprite's deadline; the other channels' throughput is reported, not judged (de25/NOTES.md)
		if (maxx <= 29 && gonex == 0) $display("PASS"); else $display("FAIL");
		$finish;
	end
endmodule
