// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/ddram_a5.sv on a DDR model: seven ADPCM channels walking through samples as jt10 does, writes of CD PCM RAM,
// the ROM copy and quiesce, at a given latency. Data right, and only a first byte (key-on, jump) meets the latency.
`timescale 1ns/1ns
module tb;
reg clk = 0; always #5 clk = ~clk;
integer LAT = 44, errors = 0, i, k, n = 0, slow = 0, first = 0, worst = 0, worstb = 0, nw = 0, ncp = 0, nq = 0;
wire [7:0] BC, BE; wire [28:0] DA; wire [63:0] DO, DI; wire BUSY, RDY, RD, WE;
reg [27:0] ra = 0, rb = 28'h0800000, wa = 0, cpa = 0; reg [2:0] rch = 0; reg rq = 0, rq2 = 0, wq = 0, wb = 0, cpreq = 0, quiesce = 0;
reg [15:0] din = 0; wire ack, ack2, wack, cpwr, cpbusy, idle; wire [7:0] d1, d2; wire [63:0] cpd;
ddram D(.DDRAM_CLK(clk), .DDRAM_BUSY(BUSY), .DDRAM_BURSTCNT(BC), .DDRAM_ADDR(DA), .DDRAM_DOUT(DO), .DDRAM_DOUT_READY(RDY), .DDRAM_RD(RD),
	.DDRAM_DIN(DI), .DDRAM_BE(BE), .DDRAM_WE(WE), .cache_reset(1'b0), .wraddr(wa), .din(din), .we_byte(wb), .we_req(wq), .we_ack(wack),
	.rdaddr(ra), .rdch(rch), .dout(d1), .rd_req(rq), .rd_ack(ack), .rdaddr2(rb), .dout2(d2), .rd_req2(rq2), .rd_ack2(ack2),
	.cpaddr(cpa), .cpdout(cpd), .cpwr(cpwr), .cpreq(cpreq), .cpbusy(cpbusy), .quiesce(quiesce), .idle(idle));
neogeo_ddr #(.MB(16)) M(.clk(clk), .latency(LAT), .hiccup(1'b1), .DDRAM_CLK(clk), .DDRAM_BUSY(BUSY), .DDRAM_BURSTCNT(BC), .DDRAM_ADDR(DA),
	.DDRAM_DOUT(DO), .DDRAM_DOUT_READY(RDY), .DDRAM_RD(RD), .DDRAM_DIN(DI), .DDRAM_BE(BE), .DDRAM_WE(WE));
function [7:0] mb(input [27:0] x); mb = M.mem[x[23:3]][x[2:0] * 8 +: 8]; endfunction
task bad(input string w, input [27:0] x, input [7:0] g, e); errors = errors + 1; if (errors < 9) $display("FAIL %s %h: %h want %h", w, x, g, e); endtask
reg [27:0] pos [0:6]; reg key [0:6];
integer t0;
// one byte of channel c, as neogeo.sv asks: the address a clock before the toggle
task get(input integer c);
	if (c < 6) begin ra <= pos[c]; rch <= c; end else rb <= pos[6];
	@(posedge clk); if (c < 6) rq <= ~rq; else rq2 <= ~rq2;
	t0 = 0; @(posedge clk);
	while (c < 6 ? ack != rq : ack2 != rq2) begin @(posedge clk); t0 = t0 + 1; end
	n = n + 1;
	if ((c < 6 ? d1 : d2) !== mb(pos[c])) bad("channel byte", pos[c], c < 6 ? d1 : d2, mb(pos[c]));
	if (key[c]) first = first + 1;
	else if (c == 6) begin if (t0 > worstb) worstb = t0; if (t0 > 1500) slow = slow + 1; end    // may wait behind a read-ahead
	else begin if (t0 > worst) worst = t0; if (t0 > 20) slow = slow + 1; end
	key[c] = 0; pos[c] = pos[c] + 1;
endtask
reg [6:0] cpi = 0;
always @(posedge clk) if (cpwr) begin cpi <= cpi + 1; if (cpd !== M.mem[cpa[23:3] + cpi]) bad("copy", cpa + cpi * 8, cpd[7:0], M.mem[cpa[23:3] + cpi]); end
initial begin
	void'($value$plusargs("lat=%d", LAT));
	for (i = 0; i < (1 << 21); i = i + 1) M.mem[i] = {$urandom, $urandom};
	for (k = 0; k < 7; k = k + 1) begin pos[k] = {$urandom} % (15 << 20); key[k] = 1; end
	repeat (20) @(posedge clk);
	for (i = 0; i < 40000; i = i + 1) begin
		// ADPCM-A reads a byte every 870 clocks, the channels in turn, ADPCM-B at most every 1,580
		for (k = 0; k < 6; k = k + 1) begin get(k); repeat (40) @(posedge clk); if (k == 3 && i % 3 == 0) get(6); repeat (LAT + 60) @(posedge clk); end
		if ($urandom_range(0, 99) == 0) begin k = $urandom_range(0, 6); pos[k] = {$urandom} % (15 << 20); key[k] = 1; end
		if (i % 64 == 9) begin                       // a write: every line is stale after it
			wa <= pos[2] + $urandom_range(0, 15); din <= $urandom; wb <= $urandom; @(posedge clk); wq <= ~wq; @(posedge clk); while (wack != wq) @(posedge clk);
			nw = nw + 1; for (k = 0; k < 7; k = k + 1) key[k] = 1;
			@(posedge clk); @(posedge clk);
			if (mb(wb ? wa : {wa[27:1], 1'b0}) !== din[7:0]) bad("write", wa, mb(wa), din[7:0]);
		end
		if (i % 500 == 77) begin cpa <= ({$urandom} % (15 << 20)) & ~28'h3FF; @(posedge clk); cpreq <= 1; while (!cpbusy) @(posedge clk); cpreq <= 0; while (cpbusy) @(posedge clk); ncp = ncp + 1; if (cpi != 0) bad("copy length", cpa, cpi, 0); end
		if (i % 50 == 31) begin
			k = $urandom_range(0, 5); pos[k] = {$urandom} % (15 << 20); key[k] = 1; get(k); repeat (LAT + 60) @(posedge clk);
			pos[k] = {pos[k][27:3] - (pos[k][2:0] == 0) + 25'd1, 3'd0}; get(k);                 // a hit in its second line: the read-ahead of the third is still owed
			quiesce <= 1; repeat (4) @(posedge clk); while (!idle) @(posedge clk); if (M.h != M.tl || RD || WE) bad("idle with a read owed", 0, 0, 0);
			repeat (50) begin @(posedge clk); if (RD | WE) bad("a command while idle", 0, 0, 0); end quiesce <= 0; nq = nq + 1; repeat (8) @(posedge clk);
		end
		if (i == 3000 && LAT > 100) i = 40000;
	end
	$display("latency %0d: %0d bytes, %0d of them first ones; the others took at most %0d clocks (B %0d), %0d of them too many; %0d writes, %0d copies, %0d parks", LAT, n, first, worst, worstb, slow, nw, ncp, nq);
	if (slow != 0) errors = errors + 1;
	$display("%s neogeo_ddram: %0d errors", (errors != 0 || M.bad != 0) ? "FAIL" : "PASS", errors);
	$finish;
end
initial begin #4000000000; $display("FAIL neogeo_ddram: timeout"); $finish; end
endmodule
