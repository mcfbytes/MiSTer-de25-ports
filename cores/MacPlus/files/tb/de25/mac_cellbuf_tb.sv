// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/flp_cellbuf.sv beside the two always blocks it replaces (se30_flp_encoder.v, tbuf), on the same pins: builds,
// play, recordings, the decoder's and the saver's reads, side changes. A RAM that returns X on a same-byte collision.
// The rare cases are placed on purpose: a cell on the clock of a pop, the head on a queued cell, a build behind a full queue, the head on the byte that
// the first idle clock writes. Compared where the core looks: trk_bit with c16_en high, dec_bit a clock after a read, but not
// after the first idle clock (de25/NOTES.md, "The FDHD's track buffer"). Run by mac_cellbuf.sh.
`timescale 1ns/1ps

module tb;
parameter SEED = 1;
parameter SPAN = 2003;                         // cells a side: short tracks wrap often, the last byte is part-filled
parameter integer SIDE1 = 200000;
integer rs = SEED;
reg clk = 0; always #16 clk = ~clk;
reg reset_n = 0, c16 = 0;
always @(posedge clk) c16 <= #1 ~c16;

reg  [18:0] pa = 0, pb = 0;
reg         trk_we = 0, trk_wbit = 0, tb_we = 0, tb_d = 0, idle = 1;
wire        abit, bbit, pend, ovf;
flp_cellbuf dut (.clk(clk), .reset_n(reset_n), .c16_en(c16), .a_addr(pa), .a_we(trk_we), .a_wbit(trk_wbit), .a_bit(abit),
	.a_pend(pend), .b_addr(pb), .b_we(tb_we), .b_wbit(tb_d), .b_idle(idle), .b_bit(bbit), .overflow(ovf));

// upstream's buffer
reg tbuf [0:524287];
reg trk_bit = 0, dec_bit = 0;
integer i;
initial for(i = 0; i < 524288; i = i + 1) tbuf[i] = 0;
always @(posedge clk) begin
	if (trk_we) tbuf[pa] <= #1 trk_wbit;
	else        trk_bit  <= #1 tbuf[pa];
end
always @(posedge clk) begin
	if (tb_we) tbuf[pb] <= #1 tb_d;
	else       dec_bit  <= #1 tbuf[pb];
end

integer early = 0;                             // cells of a build while the queue holds an older one
always @(posedge clk) if(tb_we && dut.v0) early = early + 1;

integer na = 0, nb = 0, badt = 0, badd = 0, writes = 0, builds = 0, reps = 0;
reg play = 0, rec = 0, rd_q = 0, idle_q = 1, prev_low = 0;
integer hp = 0, hs = 0, cnt = 0, per = 31;     // the head
always @(posedge clk) begin
	// the drive's use: c16_en high, no recording, and the clock before was a read
	if (play && !rec && c16 && prev_low) begin
		na = na + 1;
		if (abit !== trk_bit) begin
			badt = badt + 1;
			if (badt < 8) $display("trk_bit %b for %b at %0t, cell %0d", abit, trk_bit, $time, pa);
		end
	end
	if (rd_q) begin
		nb = nb + 1;
		if (bbit !== dec_bit) begin
			badd = badd + 1;
			if (badd < 8) $display("dec_bit %b for %b at %0t", bbit, dec_bit, $time);
		end
	end
	prev_low <= !c16 && !trk_we;
	idle_q   <= idle;
	rd_q     <= idle && idle_q && !tb_we && play;
end

function integer rnd(input integer n); rnd = $unsigned($random(rs)) % n; endfunction
function [18:0] cell_at(input integer side, input integer p); cell_at = (side ? SIDE1 : 0) + p; endfunction

// a build: both sides from cell 0, a cell a clock, with pauses anywhere in a byte. `tight`: it starts on the clock a_pend allows,
// and the head stands on the last byte of side 1, read on the first idle clock (c16_en low), when only `gd` has its cells
reg tight = 0;
task build(input integer upto); integer s, p, k; begin
	play = 0;
	@(posedge clk); #1 idle = 0;
	while(pend) begin @(posedge clk); #1; end
	if(!tight) begin repeat(3) @(posedge clk); #1; end
	k = 0;
	for(s = 0; s < 2; s = s + 1) for(p = 0; p < SPAN && k < upto; p = p + 1) begin
		if(tight && k == 2 * SPAN - 1) begin
			tb_we = 0; hs = 1; hp = SPAN - 1 - rnd(3); cnt = 0;
			repeat(2) @(posedge clk); #1.5;
			if(!c16) begin @(posedge clk); #1.5; end     // the last cell with c16_en high
		end
		tb_we = 1; pb = cell_at(s, p); tb_d = $random(rs); k = k + 1;
		if(k == upto && upto < 2 * SPAN) idle = 1;     // abandoned: the last write goes with the first idle clock
		@(posedge clk); #1;
		if(!(tight && (k < 17 || k == 2 * SPAN)) && rnd(20) == 0) begin tb_we = 0; repeat(1 + rnd(9)) @(posedge clk); #1; end
	end
	// the last write is in its register while the state is still S_DONE, then idle
	tb_we = 0; idle = 1; builds = builds + 1;
	if(upto >= 2 * SPAN) play = 1;
end endtask

// port B while idle: the decoder's walk or the saver's, near the head as often as not
reg walk = 0; integer bp = 0, bs = 0;
always @(posedge clk) if(idle && !tb_we && walk) begin
	#2;
	if(idle && !tb_we) begin
		if(rnd(200) == 0) begin bp = rnd(2) ? hp : rnd(SPAN); bs = rnd(2); end
		else if(rnd(2)) bp = (bp + 1) % SPAN;
		pb = cell_at(bs, bp);
	end
end

// the drive: a cell every 31 or 32 clocks, or 62; its position moves on a clock with c16_en high
always @(posedge clk) begin : head
	cnt = cnt + 1;
	if(c16 && cnt >= per) begin cnt = 0; hp = (hp + 1) % SPAN; end
	#1;
	if(!trk_we) pa = cell_at(hs, hp);
end

// one recorded cell on this clock, as se30_fdhd's we_r does it
integer wc = 0;
task put(input reg v); begin
	wc = (wc + 1) % SPAN;
	trk_we = 1; pa = cell_at(hs, wc); trk_wbit = v; writes = writes + 1;
	@(posedge clk); #1.5; trk_we = 0; pa = cell_at(hs, hp);
end endtask

// a recording: a 0 and a 1 on neighbouring clocks, or one alone, then at least `gap` clocks; it may change side at once
// (then the new side's first cell is a 1, and it can follow in 1 to 3 clocks)
task record(input integer n, input integer gap); integer k; reg fresh; begin
	@(posedge clk); #1.5; rec = 1; wc = hp; fresh = 0;
	for(k = 0; k < n; k = k + 1) begin
		if(!fresh && rnd(3) == 0) put(0);
		put($random(rs));
		if(!fresh && rnd(20) == 0) begin repeat(rnd(3)) @(posedge clk); #1.5 hs = 1 - hs; wc = rnd(2) ? wc : hp; fresh = 1; end
		else begin repeat(gap + rnd(20)) @(posedge clk); #1.5 fresh = 0; end
	end
	rec = 0;
end endtask

// one cell anywhere on this clock, and one read on port B; the block above compares it
task one(input [18:0] c, input reg v); begin
	trk_we = 1; pa = c; trk_wbit = v; writes = writes + 1;
	@(posedge clk); #1.5; trk_we = 0; pa = cell_at(hs, hp);
end endtask
task look(input [18:0] c); begin pb = c; @(posedge clk); #1.5; end endtask

// `nq` bytes on neighbouring clocks, then another cell of the newest one on the clock of pop number `j`; all of them read back
task on_pop(input integer nq, input integer j); integer q; reg [18:0] c, d; begin
	repeat(20 + rnd(2)) @(posedge clk); #1.5 rec = 1;
	c = cell_at(hs, 8 * (1 + rnd(200)));
	for(q = 0; q < nq; q = q + 1) one(c + 8 * q, !tbuf[c + 8 * q]);
	for(q = 1; q < j; q = q + 1) begin
		while(!dut.pop) begin @(posedge clk); #1.5; end
		@(posedge clk); #1.5;
	end
	while(!dut.pop) begin @(posedge clk); #1.5; end
	d = c + 8 * (nq - 1) + 1 + rnd(7);
	one(d, !tbuf[d]);
	repeat(20) @(posedge clk); #1.5;
	for(q = 0; q < 8 * nq; q = q + 1) look(c + q);
	repeat(2) @(posedge clk); #1.5 rec = 0;
end endtask

// the head's own cell, turned over as the recording ends: the next read of it finds the cell in the queue
task last_cell; begin
	repeat(20 + rnd(2)) @(posedge clk); #1.5 rec = 1;
	one(cell_at(hs, hp), !tbuf[cell_at(hs, hp)]);
	rec = 0; repeat(20) @(posedge clk); #1.5;
end endtask

// four queued bytes, the newest the first one that the build writes, 12 clocks from the RAM when the build is asked for
task full_queue; integer q; begin
	repeat(20 + rnd(2)) @(posedge clk); #1.5 rec = 1; hs = 0;
	for(q = 0; q < 3; q = q + 1) one(cell_at(0, 800 + 8 * q), $random(rs));
	while(!dut.pop) begin @(posedge clk); #1.5; end
	one(cell_at(0, rnd(8)), $random(rs));
	rec = 0; tight = 1; build(2 * SPAN); tight = 0;
	repeat(4) @(posedge clk); #1.5;
	for(q = 0; q < 8; q = q + 1) look(cell_at(0, q));
	for(q = 0; q < 3; q = q + 1) look(cell_at(1, SPAN - 1 - q));
	repeat(2) @(posedge clk); #1.5;
end endtask

integer nq, np;
initial begin
	repeat(6) @(posedge clk); #1 reset_n = 1;
	for(reps = 0; reps < 40; reps = reps + 1) begin
		per = rnd(2) ? 31 : 64;
		if(rnd(4) == 0) build(1 + rnd(2 * SPAN - 1));   // abandoned by a seek
		if(rnd(2)) repeat(rnd(6)) @(posedge clk);
		build(2 * SPAN);
		walk = 1;
		repeat(rnd(4000)) @(posedge clk);
		repeat(4) begin record(1 + rnd(400), 16); repeat(rnd(6000)) @(posedge clk); #1.5 hs = rnd(2); end
		walk = 0;
		for(nq = 1; nq < 4; nq = nq + 1) for(np = 1; np <= nq; np = np + 1) on_pop(nq, np);
		repeat(6) last_cell;
		full_queue;
		walk = 1;
		// a recording that ends in a seek: the build follows its last cell
		record(8, 16); put(1); walk = 0;
	end
	$display("builds %0d, cells written %0d, trk_bit compared %0d wrong %0d, dec_bit compared %0d wrong %0d, early cells %0d, overflow %b",
		builds, writes, na, badt, nb, badd, early, ovf);
	if(badt == 0 && badd == 0 && early == 0 && !ovf && na > 5000 && nb > 100000 && writes > 5000) $display("PASS"); else $display("FAIL");
	$finish(0);
end
endmodule

// the framework's a5_tdp (new data on the writing port), with X where one port reads the byte the other one writes
module a5_tdp #(parameter ABITS = 8, BYTES = 1, BSIZE = 8, INIT = " ") (
	input wire clock,
	input wire [ABITS-1:0] address_a, input wire [BYTES*BSIZE-1:0] data_a, input wire wren_a, input wire [BYTES-1:0] byteena_a,
	output reg [BYTES*BSIZE-1:0] q_a,
	input wire [ABITS-1:0] address_b, input wire [BYTES*BSIZE-1:0] data_b, input wire wren_b, input wire [BYTES-1:0] byteena_b,
	output reg [BYTES*BSIZE-1:0] q_b);
reg [BYTES*BSIZE-1:0] mem [0:2**ABITS-1];
wire same = address_a == address_b;
integer i;
initial for(i = 0; i < 2**ABITS; i = i + 1) mem[i] = 0;
always @(posedge clock) begin
	if(wren_a) mem[address_a] <= (wren_b && same) ? 'x : data_a;
	if(wren_b && !(wren_a && same)) mem[address_b] <= data_b;
	q_a <= wren_a ? data_a : (wren_b && same) ? 'x : mem[address_a];
	q_b <= wren_b ? data_b : (wren_a && same) ? 'x : mem[address_b];
end
endmodule
