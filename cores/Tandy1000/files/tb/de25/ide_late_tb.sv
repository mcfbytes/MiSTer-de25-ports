// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/common/ide.v alone, clock by clock: a second command after a sector is written and before the host has polled for it.
// The host keeps its own transfer state, as Main does. +C: clocks from the last data word to the command, +P: to the poll.
`timescale 1ns/1ps
module dpram #(parameter AW = 12, DW = 16) (input clock, input [AW-1:0] address_a, address_b, input [DW-1:0] data_a, data_b, input wren_a, wren_b,
	output reg [DW-1:0] q_a, q_b);
reg [DW-1:0] m [1<<AW];
always @(posedge clock) begin q_a <= m[address_a]; if (wren_a) m[address_a] <= data_a; end
always @(posedge clock) begin q_b <= m[address_b]; if (wren_b) m[address_b] <= data_b; end
endmodule

module ide_late_tb;
reg clk = 0; always #10 clk = ~clk;
int now = 0; always @(posedge clk) now <= now + 1;
reg rst_n = 0, iow = 0, ior = 0, poll = 0, mw = 0, mr = 0; reg [3:0] ia = 0, ma = 0; reg [31:0] id = 0; reg [15:0] md = 0;
wire [31:0] iq; wire [15:0] mq; wire [2:0] request; wire irq, drq, nod, iwait, ign; wire [1:0] den;
ide dut (.clk(clk), .rst_n(rst_n), .irq(irq), .drq(drq), .use_fast(1'b0), .no_data(nod), .drive_en(den), .io_address(ia), .io_read(ior), .io_readdata(iq),
	.io_write(iow), .io_writedata(id), .io_32(1'b0), .io_wait(iwait), .request(request), .mgmt_address(ma),
`ifndef OLD_PORT
	.mgmt_poll(poll), .mgmt_write_i(mw),
`else
	.mgmt_write(mw),
`endif
	.mgmt_writedata(md), .mgmt_read(mr), .mgmt_readdata(mq), .primary_only(1'b0), .secondary_only(1'b0), .ignore_access(ign));

// the host
reg [15:0] disk [0:63][0:255]; int stored [64];
int poll_at = 0, left = 0, lba = 0, blk = 1, polls5 = 0; bit gate = 1, wr = 0; logic [2:0] r; logic [15:0] w [6];
int mgap = 3, mlate = 0;                // clocks between two of the host's words, and at most before a task file
semaphore port = new(1);
task automatic mwr(input [3:0] a, input [15:0] d); port.get(1); @(negedge clk) begin ma = a; md = d; mw = 1; end @(negedge clk) mw = 0; repeat (mgap) @(negedge clk); port.put(1); endtask
task automatic mrd(input [3:0] a, output [15:0] d); port.get(1); @(negedge clk) begin ma = a; mr = 1; end repeat (2) @(negedge clk); d = mq; mr = 0; repeat (3) @(negedge clk); port.put(1); endtask
bit brk = 0; int behind = 0;
// +BREAK, what the rule forbids the host: one answer in four stands on the ring while the host polls on
task automatic play(input logic [15:0] q [6], input int t); repeat (t) @(negedge clk); for (int i = 0; i < 6; i++) mwr(i, q[i]); endtask
task file(input [7:0] st);
	automatic logic [15:0] q [6] = '{16'(blk), {8'(lba == 0 ? 0 : lba - 1), 8'(left)}, 16'd0, 16'd0, 16'd0, {st, 8'hE0}};
	if (mlate != 0) repeat ($urandom_range(mlate)) @(negedge clk);
	if (brk && mlate != 0 && $urandom_range(3) == 0) begin behind++; fork play(q, $urandom_range(300)); join_none end
	else for (int i = 0; i < 6; i++) mwr(i, q[i]);
endtask
task next(); blk = left < mult ? left : mult;
	if (wr) file(8'h58);
	else begin mrd(0, w[0]); for (int s = 0; s < blk; s++) for (int i = 0; i < 256; i++) mwr(15, disk[(lba + s) % 64][i]); lba += blk; left -= blk; file(left ? 8'h58 : 8'h5A); end
endtask
int mult = 1; logic [15:0] x;
task serve(input [2:0] q);
	for (int i = 0; i < 6; i++) mrd(i, w[i]);
	if (q == 6) begin left = 0; blk = 1; file(8'h50); end
	else if (q == 4) begin lba = w[1][15:8]; left = w[1][7:0] == 0 ? 256 : w[1][7:0]; wr = w[5][15:8] == 8'h30 || w[5][15:8] == 8'hC5; mult = w[5][15:12] == 4'hC ? 2 : 1; next(); end
	else if (q == 5) begin
		polls5++;
		if (wr && left) begin
			for (int s = 0; s < blk; s++) begin for (int i = 0; i < 256; i++) begin mrd(15, x); disk[(lba + s) % 64][i] = x; end stored[(lba + s) % 64]++; end
			lba += blk; left -= blk; if (left) next(); else file(8'h50);
		end else if (left) next(); else file(8'h50);
	end
endtask
bit fresh = 0;
initial forever begin
	@(negedge clk); if (rst_n && (gate || (poll_at != 0 && now >= poll_at))) begin
		if (!gate) begin poll_at = 0; end
		if (fresh) begin fresh = 0; left = 0; end
		r = request; poll = 1; @(negedge clk) poll = 0; if (r != 0) serve(r); if (gate) repeat (mlate != 0 ? $urandom_range(mlate) : 40) @(negedge clk);
	end
end

// the guest
task out(input [3:0] a, input [7:0] d); @(negedge clk) begin ia = a; id = {24'd0, d}; iow = 1; end @(negedge clk) iow = 0; endtask
task in(input [3:0] a, output [15:0] d); @(negedge clk) begin ia = a; ior = 1; end @(negedge clk) ior = 0; d = iq[15:0]; repeat (2) @(negedge clk); endtask
logic [15:0] v; int bad = 0, hung = 0;
int lim = 20000;
task automatic until_(input drqs); int n = 0; do begin in(7, v); n++; end while ((v[7] || v[3] != drqs) && n < lim); if (n >= lim) hung = 1; endtask
task automatic idle(); int n = 0; do begin in(7, v); n++; end while (v[7] && n < lim); if (v[7]) hung = 1; endtask   // BSY alone
task regs(input int a, n); out(2, 8'(n)); out(3, 8'(a)); out(4, 0); out(5, 0); out(6, 8'hE0); endtask
int last;
task data(input int a, stamp); for (int i = 0; i < 256; i++) begin @(negedge clk) begin ia = 0; id = 32'(i == 0 ? a : stamp + i); iow = 1; end last = now; @(negedge clk) iow = 0; repeat (2) @(negedge clk); end endtask
task at(input int t, input [3:0] a, input [7:0] d); while (now < t) @(negedge clk); ia = a; id = {24'd0, d}; iow = 1; @(negedge clk) iow = 0; endtask
task check(input int a, n, input string what); for (int s = 0; s < n; s++) begin until_(1); if (hung) return; for (int i = 0; i < 256; i++) begin in(0, v); if (v !== disk[a + s][i]) bad |= 2; end end until_(0); endtask

int c, p, t3, ends, runs = 0, fails = 0, lost = 0, hangs = 0; string k;
task one();                            // one case: k, the command c clocks and the poll p clocks behind the last word
	automatic int s0 = 10, n1 = 1, stamp; bad = 0; hung = 0; gate = 1; poll_at = 0; polls5 = 0; runs++; stamp = 16'h1000 + runs * 7;
	if (k == "multi" || k == "middle") n1 = 4;
	for (int i = 0; i < 64; i++) begin stored[i] = 0; for (int j = 0; j < 256; j++) disk[i][j] = 16'(i * 1000 + j); end
	repeat (300) @(negedge clk); rst_n = 0; repeat (5) @(negedge clk); rst_n = 1; repeat (300) @(negedge clk);
	until_(0); regs(s0, n1); out(7, n1 == 4 ? 8'hC5 : 8'h30);
	ends = k == "multi" ? 4 : k == "middle" ? 2 : 1;
	for (int s = 0; s < ends; s++) begin if (s == 0 || s == 2) until_(1); if (s >= ends - (n1 == 4 ? 2 : 1)) begin repeat (60) @(negedge clk); gate = 0; end data(s0 + s, stamp); end
	// the registers of the second command stand before the last word here, so that every distance can be tried
	poll_at = p > 0 ? last + p : 0;
	if (k == "srst") begin at(last + c, 14, 8'h04); repeat (20) @(negedge clk); out(14, 0); end
	else begin
		force dut.sector_count = 16'd1; force dut.sector = 16'(k == "wrwr" ? 20 : 30); at(last + c, 7, k == "wrwr" ? 8'h30 : 8'h20);
		repeat (2) @(negedge clk); release dut.sector_count; release dut.sector;
	end
	if (k == "third") begin force dut.sector = 16'd40; force dut.sector_count = 16'd1; at(last + t3, 7, 8'h20); @(negedge clk); release dut.sector; release dut.sector_count; end
	if (k == "never" || k == "fresh") begin
		repeat (200000) @(negedge clk) if (dut.status !== 8'h80) bad |= 8;
		if (dut.request == 0) bad |= 8; if (k == "fresh") fresh = 1;
	end
	else while (poll_at != 0) @(negedge clk);
	repeat (4) @(negedge clk); gate = 1;
	if (k == "wrwr") begin until_(1); if (!hung) begin data(20, stamp + 5); until_(0); if (stored[20] != 1 || disk[20][9] !== 16'(stamp + 14)) bad |= 4; end end
	else if (k == "srst") until_(0);
	else check(k == "third" ? 40 : 30, 1, k);
	for (int s = 0; s < ends; s++) if (stored[s0 + s] != 1 || disk[s0 + s][0] !== 16'(s0 + s) || disk[s0 + s][9] !== 16'(stamp + 9)) bad |= 1;
	if (hung) bad |= 16; if (bad[0]) lost++; if (hung) hangs++;
	// a host that starts afresh has lost its transfer state: the sector may be lost (known)
	if (k == "fresh" && bad == 1) bad = 0;
	if (bad != 0) begin fails++; if (fails < 4) $display("BENCH %s, command %0d, poll %0d, third %0d: %s%s%s%s%s", k, c, p, t3, bad[0] ? "the written sector lost " : "", bad[1] ? "wrong data " : "", bad[2] ? "second write lost " : "", bad[3] ? "BSY fell " : "", bad[4] ? "hangs" : ""); end
endtask
// the answer of a read lands anywhere around the registers and the command of a write or a read that does not wait for it:
// T clocks from the read's command to the first register, GAP clocks between two of the guest's bus cycles
int ns = 1500, gap, t0, stray = 0, strays = 0;
task over(input int w2);
	automatic int stamp; bad = 0; hung = 0; gate = 1; poll_at = 0; runs++; stamp = 16'h2000 + (runs & 16'h0FFF) * 3;
	for (int i = 0; i < 64; i++) begin stored[i] = 0; for (int j = 0; j < 256; j++) disk[i][j] = 16'(i * 1000 + j); end
	repeat (100) @(negedge clk); rst_n = 0; repeat (5) @(negedge clk); rst_n = 1; repeat (200) @(negedge clk);
	until_(0); regs(2, 2); out(7, 8'hC4); last = now;
	if (w2 > 1) begin                                     // 2 the drive's reset, 3 the machine's, then a write that waits
		if (w2 == 2) begin at(last + t0, 14, 8'h04); repeat (gap) @(negedge clk); out(14, 0); end
		else begin while (now < last + t0) @(negedge clk); rst_n = 0; repeat (gap) @(negedge clk); rst_n = 1; end
		until_(0); if (v[7:0] !== 8'h50) bad |= 8; t0 = t0 + 100000; last = now - t0 + gap;
	end
	at(last + t0, 6, 8'hE0); at(last + t0 + gap, 2, 1); at(last + t0 + 2 * gap, 3, 20); at(last + t0 + 3 * gap, 4, 0); at(last + t0 + 4 * gap, 5, 0);
	at(last + t0 + 5 * gap, 7, w2 != 0 ? 8'h30 : 8'h20); if (w2 > 1) t0 = t0 - 100000;
	if (w2 != 0) begin
		until_(1); if (!hung) begin data(20, stamp); idle; repeat (400) @(negedge clk); end   // the program looks at BSY alone
		if (!hung && (stored[20] != 1 || disk[20][9] !== 16'(stamp + 9))) bad |= 1;
	end else check(20, 1, k);
	for (int i = 0; i < 64; i++) if (i != 20) for (int j = 0; j < 256; j++) if (disk[i][j] !== 16'(i * 1000 + j)) begin bad |= 32; stray = i; end
	if (hung) bad |= 16;
	if (bad != 0) begin fails++; if (bad[0]) lost++; if (hung) hangs++; if (bad[5]) strays++; if (++nb < 4) $display("BENCH %s, gap %0d, first register %0d clocks after the read's command: %s%s%s%s", k, gap, t0, bad[0] ? "the sector is not where it belongs " : "", bad[5] ? $sformatf("written to %0d instead ", stray) : "", bad[1] ? "wrong data " : "", bad[4] ? "hangs" : ""); end
endtask
int nb, lo_t, hi_t, h0, y0;
// a program that does anything at any time: registers in any order, commands and resets with or without a look at BSY, transfers
// left half way. want: the disk as it must be, a sector counts when all its words are taken. Every sector is compared at the end.
reg [15:0] want [0:63][0:255]; int acc = 0, rdn = 0, wild = 0, cut = 0, poked = 0;
task automatic soak(input int seed);
	automatic int lb, n, op, w; automatic bit rude, ok, mul; automatic int m; automatic int ord [5]; bad = 0; hung = 0; gate = 1; poll_at = 0; runs++; k = "soak"; void'($urandom(seed));
	mgap = $urandom_range(6, 1); mlate = $urandom_range(400, 1);
	for (int i = 0; i < 64; i++) for (int j = 0; j < 256; j++) begin disk[i][j] = j == 0 ? i : 16'(i * 1000 + j); want[i][j] = disk[i][j]; end
	repeat (3000) @(negedge clk); rst_n = 0; repeat (5) @(negedge clk); rst_n = 1; until_(0);
	for (int o = 0; o < 40 && bad == 0 && !hung; o++) begin
		op = $urandom_range(9); mul = op[0]; m = mul ? 2 : 1; n = $urandom_range(5, 1); lb = $urandom_range(58); rude = $urandom_range(3) != 0;
		if (rude) begin wild++; repeat ($urandom_range(3) == 0 ? $urandom_range(3000) : $urandom_range(300)) @(negedge clk); end else idle;
		if (hung) break;
		if (op == 9) begin out(14, 4); repeat ($urandom_range(60, 4)) @(negedge clk); out(14, 0); if (rude) continue; idle; continue; end
		for (int i = 0; i < 5; i++) ord[i] = i; ord.shuffle();
		foreach (ord[i]) begin
			case (ord[i]) 0: out(2, 8'(n)); 1: out(3, 8'(lb)); 2: out(4, 0); 3: out(5, 0); default: out(6, 8'hE0); endcase
			repeat ($urandom_range(3) == 0 ? $urandom_range(60) : 2) @(negedge clk); end
		out(7, op < 4 ? (mul ? 8'hC4 : 8'h20) : (mul ? 8'hC5 : 8'h30));
		if (rude && $urandom_range(2) == 0) begin repeat ($urandom_range(80)) @(negedge clk); out(4'($urandom_range(5, 2)), 8'($urandom_range(255))); poked++; end   // a register behind the command
		if (rude && $urandom_range(2) == 0) continue;                                         // the command is left alone
		ok = 1;
		for (int s = 0; s < n && ok; s++) begin
			if (s % m == 0) begin if (s != 0 && rude && $urandom_range(4) == 0) break; until_(1); if (hung) break; end
			w = rude && $urandom_range(5) == 0 ? $urandom_range(255) : 256; if (w != 256) begin ok = 0; cut++; end
			for (int i = 0; i < w; i++) if (op < 4) begin in(0, v); if (v !== want[lb + s][i]) bad |= 2; end
			else begin @(negedge clk) begin ia = 0; id = 32'(i == 0 ? lb + s : {8'(seed), 8'(o)} ^ (i * 257)); iow = 1; end @(negedge clk) iow = 0; repeat (2) @(negedge clk); end
			if (ok && op < 4) rdn++;                     // a block of a write counts with its last word
			if (ok && op >= 4 && (s % m == m - 1 || s == n - 1)) begin acc++; for (int q = s - s % m; q <= s; q++) for (int i = 0; i < 256; i++) want[lb + q][i] = i == 0 ? lb + q : {8'(seed), 8'(o)} ^ (i * 257); end
		end
	end
	idle; repeat (6000) @(negedge clk);
	for (int i = 0; i < 64; i++) for (int j = 0; j < 256; j++) if (disk[i][j] !== want[i][j]) begin bad |= disk[i][0] !== 16'(i) ? 32 : 1; stray = i; end
	if (hung) bad |= 16; mgap = 3; mlate = 0;
	if (bad != 0) begin fails++; if (bad[0]) lost++; if (bad[5]) strays++; if (hung) hangs++; if (++nb < 4) $display("BENCH soak %0d: %s%s%s%s", seed, bad[0] ? $sformatf("sector %0d is not what was written ", stray) : "", bad[5] ? $sformatf("sector %0d holds another's data ", stray) : "", bad[1] ? "wrong data read " : "", bad[4] ? "hangs" : ""); end
endtask
always @(fails) if (fails >= 20 && $test$plusargs("STOP")) begin $display("FAIL after %0d cases: the sector lost in %0d, a hang in %0d, another sector changed in %0d", runs, lost, hangs, strays); $finish; end
string ks [5] = '{"wrrd", "wrwr", "multi", "middle", "srst"}; int f0, r0, lo = 0;
initial begin
	repeat (5) @(negedge clk); rst_n = 1; repeat (3) @(negedge clk); mwr(6, 16'h0009);
	if ($value$plusargs("SOAK=%d", ns)) ; brk = $test$plusargs("BREAK");
	if (!$test$plusargs("OVER")) begin
	foreach (ks[i]) begin k = ks[i]; f0 = fails; r0 = runs; lo = 0; for (c = 3; c <= 16; c++) for (p = 3; p <= 18; p++) begin one(); if (k == "srst" && stored[10] == 0) lo++; end
		$display("%s: %0d cases, %0d wrong%s", k, runs - r0, fails - f0, k == "srst" ? $sformatf(", the sector lost in %0d", lo) : ""); end
	k = "third"; f0 = fails; r0 = runs; for (c = 4; c <= 6; c++) for (t3 = c + 4; t3 <= 20; t3++) for (p = 3; p <= 24; p++) one(); $display("third: %0d cases, %0d wrong", runs - r0, fails - f0); t3 = 0;
	c = 8; p = 0; k = "never"; f0 = fails; one(); $display("never: BSY for 200000 clocks, then the host comes: %0d wrong", fails - f0);
	k = "fresh"; f0 = fails; one(); $display("fresh: the host comes without its transfer state: %0d wrong, the sector %s", fails - f0, stored[10] ? "kept" : "lost");
	end else lim = 3000;
	for (int w2 = 0; w2 < 4; w2++) for (int g = 0; g < 3; g++) begin gap = g == 0 ? 4 : g == 1 ? 23 : 60; k = w2 == 0 ? "over_read" : w2 == 1 ? "over_write" : w2 == 2 ? "over_reset" : "over_machine_reset"; f0 = fails; r0 = runs; nb = 0; lo_t = 0; hi_t = 0; h0 = hangs; y0 = strays;
		for (t0 = 2; t0 < 2900; t0++) begin automatic int f1 = fails; over(w2); if (fails != f1) begin if (lo_t == 0) lo_t = t0; hi_t = t0; end end
		$display("%s, gap %0d: %0d cases, %0d wrong, first register %0d to %0d; %0d hang, %0d with another sector changed", k, gap, runs - r0, fails - f0, lo_t, hi_t, hangs - h0, strays - y0); end
	f0 = fails; h0 = hangs; y0 = strays; nb = 0; r0 = lost; for (int i = 1; i <= ns; i++) soak(i);
	$display("soak: %0d programs, %0d acts without a look at BSY, %0d blocks written and %0d sectors read whole, %0d cut, %0d registers written behind a command; %0d wrong: %0d lost or old, %0d another sector changed, %0d hang", ns, wild, acc, rdn, cut, poked, fails - f0, lost - r0, strays - y0, hangs - h0);
	if (brk) $display("the host polled on over %0d answers", behind);
	if (fails == 0) $display("PASS %0d cases", runs); else $display("FAIL %0d of %0d cases: the sector lost in %0d, a hang in %0d", fails, runs, lost, hangs); $finish;
end
endmodule
