// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/cdi_rows.sh: three cdi_row_cache as the macroblock workers use them and a player's line bursts, through
// cdi_ddr_mux4, on a memory with LAT clocks of read latency and ddr_ll's order rules (cdi_ll_rule.sv). Every pixel read is compared with a reference picture
// memory, every word of a player burst too, and the memory with the reference at the end. Clocks a CPU waited are printed.
`timescale 1ns/1ps
`include "bus.svh"

module cdi_rows_tb;
parameter LAT = 35;                      // clk_mpeg clocks, command to first word (35 at 86 MHz: 407 ns)
parameter WLAT = 35;                     // a write's start to its answer
parameter BLOCKS = 300;                  // blocks a worker
parameter DW = 384;                      // picture stride, bytes
localparam AW = 18;                      // the bench's memory, 8-byte words

bit clk = 0;
always #5 clk = ~clk;

bit [63:0] mem [0:2**AW-1];
bit [63:0] gold [0:2**AW-1];
initial for (int i = 0; i < 2**AW; i++) begin
	mem[i] = {$urandom, $urandom};
	gold[i] = mem[i];
end

ddr_if x ();
ddr_if pl ();
ddr_if w0 ();
ddr_if w1 ();
ddr_if w2 ();
cdi_ddr_mux4 mux (.clk(clk), .x(x), .a(pl), .b(w0), .c(w1), .d(w2));

/////////////////////////////// the memory: in order, one word a clock, busy now and then, ddr_ll's rules

longint ll_wait;
bit     ll_hit, ll_busy;
int     hits = 0, reads = 0;
cdi_ll_rule #(.LAT(LAT), .WLAT(WLAT)) ll (.clk(clk), .rd(!x.busy && x.read), .wr(!x.busy && x.write), .addr(x.addr),
	.n(x.burstcnt), .wait_n(ll_wait), .hit(ll_hit), .busy(ll_busy));

bit [63:0] rq_d [$];
longint    rq_t [$];
longint    now = 0;
int        errs = 0;
bit        busy = 0, rdy = 0;
bit [63:0] rdata;
assign x.busy = busy || ll_busy;
assign x.rdata = rdata;
assign x.rdata_ready = rdy;

always @(posedge clk) begin
	now <= now + 1;
	busy <= ($urandom % 4) == 0;
	if (!x.busy && x.read) begin
		reads <= reads + 1;
		if (ll_hit) hits <= hits + 1;
	end
	if (!x.busy && x.read && x.write) begin errs++; $display("FAIL read and write together"); end
	if (!x.busy && (x.read || x.write) && x.addr[28:AW] != 11'(29'h0600_0000 >> AW)) begin
		errs++; $display("FAIL address %h", x.addr);
	end
	if (!x.busy && x.write) for (int i = 0; i < 8; i++) if (x.byteenable[i]) mem[x.addr[AW-1:0]][8*i +: 8] <= x.wdata[8*i +: 8];
	if (!x.busy && x.read) for (int i = 0; i < int'(x.burstcnt); i++) begin
		rq_d.push_back(mem[x.addr[AW-1:0] + AW'(i)]);
		rq_t.push_back(now + ll_wait);
	end
	rdy <= 0;
	rdata <= {$urandom, $urandom};
	if (rq_t.size() != 0 && rq_t[0] <= now) begin
		rdy <= 1;
		rdata <= rq_d.pop_front();
		void'(rq_t.pop_front());
	end
end

/////////////////////////////// the workers

bit  [2:0] fin = 0;
bit        clr = 1;
longint    waited [3];
int        pixels [3];

for (genvar g = 0; g < 3; g++) begin : wk
	bit         valid = 0, write = 0, inval = 0;
	bit  [27:0] adr = 0;
	bit  [31:0] data = 0, rdata_c;
	bit   [3:0] mask = 0;
	wire        ready, rsp;

	if (g == 0)      cdi_row_cache u (.clk(clk), .reset(clr), .valid(valid), .ready(ready), .write(write), .address(adr),
		.data(data), .mask(mask), .rsp(rsp), .rdata(rdata_c), .invalidate(inval), .ddr(w0));
	else if (g == 1) cdi_row_cache u (.clk(clk), .reset(clr), .valid(valid), .ready(ready), .write(write), .address(adr),
		.data(data), .mask(mask), .rsp(rsp), .rdata(rdata_c), .invalidate(inval), .ddr(w1));
	else             cdi_row_cache u (.clk(clk), .reset(clr), .valid(valid), .ready(ready), .write(write), .address(adr),
		.data(data), .mask(mask), .rsp(rsp), .rdata(rdata_c), .invalidate(inval), .ddr(w2));

	// the CPU's side moves and looks at the falling edge: a pulse of one clock cannot be missed
	task automatic rd8(input int a, output bit [7:0] v);
		longint t0;
		@(negedge clk);
		valid = 1; write = 0; adr = 28'(a); t0 = now;
		#1 while (!ready) begin @(negedge clk); #1; end
		@(negedge clk);
		valid = 0;
		while (!rsp) @(negedge clk);
		v = rdata_c[8 * (a & 3) +: 8];
		if (v != gold[a >> 3][8 * (a & 7) +: 8]) begin
			errs++;
			if (errs < 10) $display("FAIL worker %0d at %0t: byte %h is %h, wanted %h", g, $time, a, v, gold[a >> 3][8 * (a & 7) +: 8]);
		end
		waited[g] += now - t0 - 1;
		pixels[g]++;
	endtask
	task automatic wr8(input int a, input bit [7:0] v);
		@(negedge clk);
		valid = 1; write = 1; adr = 28'(a); data = {4{v}}; mask = 4'(1 << (a & 3));
		#1 while (!ready) begin @(negedge clk); #1; end
		@(negedge clk);
		valid = 0; write = 0;
		gold[a >> 3][8 * (a & 7) +: 8] = v;
	endtask

	// sw/mpeg_video's PLM_BLOCK_SET: from a picture at S into this worker's own column of the picture at D
	task automatic block(input int s, input int d, input int h, input int n, input bit oh, input bit ov, input bit ip, input bit nos);
		bit [7:0] p, q;
		int       sum;
		@(negedge clk); inval = 1; @(negedge clk); inval = 0;
		for (int y = 0; y < h; y++) for (int i = 0; i < n; i++) begin
			sum = $urandom;
			if (!nos) begin
				rd8(s + y * DW + i, p); sum = p;
				if (oh) begin rd8(s + y * DW + i + 1, q); sum += q; end
				if (ov) begin rd8(s + (y + 1) * DW + i, q); sum += q; end
			end
			if (ip) begin rd8(d + y * DW + i, q); sum += q; end
			repeat ($urandom % 6) @(negedge clk);
			wr8(d + y * DW + i, 8'(sum));
		end
	endtask

	initial begin
		int n, s, d;
		repeat (20) @(posedge clk);
		for (int b = 0; b < BLOCKS; b++) begin
			n = ($urandom % 3) == 0 ? 8 : 16;
			s = ($urandom % 400) * DW + $urandom % (DW - 24);                       // the first MB: a picture nobody writes
			// a macroblock column of its own, in the same macroblock row as the others' blocks
			d = 1024 * 1024 + (b % 100) * 16 * DW + (g + 3 * ($urandom % 8)) * 16;
			block(s, d, n, n, 1'($urandom), 1'($urandom), 1'($urandom), ($urandom % 4) == 0);
			// the same four rows twice: the second time the cache still has them, from before they were written
			if (b % 4 == 0) repeat (2) block(s, d, 4, 8, 1'b0, 1'b0, 1'b1, 1'b1);
		end
		fin[g] = 1;
	end
end

/////////////////////////////// the player: bursts from the picture nobody writes

int pl_left = 0, pl_words = 0, pl_pause = 0;
bit [AW-1:0] pl_a;
bit          pl_rd = 0;
bit   [7:0]  pl_n = 1;
assign pl.read = pl_rd;
assign pl.write = 0;
assign pl.addr = {11'(29'h0600_0000 >> AW), pl_a};
assign pl.burstcnt = pl_n;
assign pl.byteenable = 8'hff;
assign pl.wdata = 0;
assign pl.acquire = pl_left != 0;
bit [AW-1:0] pl_next;
always @(posedge clk) begin
	if (!pl.busy) pl_rd <= 0;
	if (pl_left == 0) begin
		pl_pause <= pl_pause + 1;
		if (pl_pause == 600) begin
			pl_pause <= 0;
			pl_rd <= 1; pl_a <= AW'($urandom % 100000); pl_n <= 8'(25 + $urandom % 25);
			pl_left <= -1;
		end
	end else if (pl_left == -1) begin
		pl_left <= int'(pl_n); pl_next <= pl_a;
	end
	if (pl.rdata_ready) begin
		if (pl.rdata != gold[pl_next]) begin errs++; $display("FAIL player word %h", pl_next); end
		pl_next <= pl_next + 1;
		pl_left <= pl_left - 1;
		pl_words <= pl_words + 1;
	end
end

// nothing moves for 20,000 clocks: a lost command or word
int sum_q = 0, still = 0;
always @(posedge clk) begin
	sum_q <= pixels[0] + pixels[1] + pixels[2];
	still <= (sum_q == pixels[0] + pixels[1] + pixels[2] && fin != 3'b111) ? still + 1 : 0;
	if (still == 20000) begin $display("FAIL cdi_rows: a worker hangs"); $finish; end
end

initial begin
	repeat (10) @(posedge clk);
	clr <= 0;
	while (fin != 3'b111) @(posedge clk);
	repeat (2000) @(posedge clk);
	for (int i = 0; i < 2**AW; i++) if (mem[i] != gold[i]) begin
		// a word whose last byte was not written stays in the merge register, on the DE10 too
		errs++;
		if (errs < 10) $display("FAIL memory word %h is %h, wanted %h", i, mem[i], gold[i]);
	end
	for (int g = 0; g < 3; g++) $display("worker %0d: %0d pixels read, %0d clocks waited (LAT %0d)", g, pixels[g], waited[g], LAT);
	$display("worker reads that waited for a write, the player's included: %0d of %0d (WLAT %0d)", hits, reads, WLAT);
	if (errs == 0 && pl_words > 1000) $display("PASS cdi_rows: %0d player words", pl_words);
	else $display("FAIL cdi_rows: %0d errors, %0d player words", errs, pl_words);
	$finish;
end
endmodule
