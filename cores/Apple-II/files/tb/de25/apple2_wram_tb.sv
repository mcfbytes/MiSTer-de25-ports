// SPDX-License-Identifier: GPL-3.0-or-later
// woz_bram (de25/rtl/apple2_ram_a5.sv) against upstream's on the gated clock (tb/de25/apple2_bench.sh wram). Sixteen words,
// so the ports meet often. Where one port reads the word the other writes, the new word is expected; elsewhere upstream's.
`timescale 1ns/1ps
// a5_tdp as M20K with no_rw_check may answer: X for such a read
module a5_tdp #(parameter ABITS = 8, BYTES = 1, BSIZE = 8, INIT = " ") (
	input wire clock,
	input wire [ABITS-1:0] address_a, input wire [BYTES*BSIZE-1:0] data_a, input wire wren_a, input wire [BYTES-1:0] byteena_a,
	output reg [BYTES*BSIZE-1:0] q_a,
	input wire [ABITS-1:0] address_b, input wire [BYTES*BSIZE-1:0] data_b, input wire wren_b, input wire [BYTES-1:0] byteena_b,
	output reg [BYTES*BSIZE-1:0] q_b
);
reg [BYTES*BSIZE-1:0] mem [0:2**ABITS-1];
wire same = address_a == address_b;
always @(posedge clock) begin
	if (wren_a) mem[address_a] <= data_a;
	if (wren_b) mem[address_b] <= data_b;
	q_a <= wren_a ? data_a : (wren_b && same) ? {BYTES*BSIZE{1'bx}} : mem[address_a];
	q_b <= wren_b ? data_b : (wren_a && same) ? {BYTES*BSIZE{1'bx}} : mem[address_b];
end
endmodule

module apple2_wram_tb;
`ifdef NO_FWD
localparam FWD = 0;
`else
localparam FWD = 1;
`endif
reg clk = 0; always #35 clk = ~clk;
reg en = 1; wire gclk = clk & en;
reg wa = 0, wb = 0; reg [3:0] aa = 0, ab = 0; reg [7:0] da = 0, db = 0;
wire [7:0] qa0, qb0, qa1, qb1;
old_woz_bram #(.width_a(8), .widthad_a(4)) u0(.clock_a(gclk), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(qa0),
	.clock_b(gclk), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(qb0));
woz_bram #(.width_a(8), .widthad_a(4), .FWD(FWD)) u1(.CE(en), .clock_a(clk), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(qa1),
	.clock_b(clk), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(qb1));

integer seed = 6502, bad = 0, n, met = 0, stops = 0, r;
reg ma = 0, mb = 0; reg [7:0] na = 0, nb = 0;   // the last enabled edge was such a read, and its new word
wire [7:0] xa = ma ? na : qa0, xb = mb ? nb : qb0;
initial begin
	for (n = 0; n < 200000; n = n + 1) begin
		@(negedge clk);
		if (n > 40 && (qa1 !== xa || qb1 !== xb)) begin
			bad = bad + 1;
			if (bad < 6) $display("FAIL %0t: a %h want %h, b %h want %h", $time, qa1, xa, qb1, xb);
		end
		r = $random(seed);
		en = (n < 40) || (r[1:0] != 0);
		wa = (n < 40) || r[2]; wb = (n >= 40) && r[3];
		aa = (n < 40) ? n[3:0] : r[7:4]; ab = r[11:8]; da = r[19:12]; db = r[27:20];
		if (wa && wb && aa == ab) wb = 0;            // two writes to one word: undefined on the DE10 too
		if (en) begin
			ma = wb && !wa && aa == ab; mb = wa && !wb && aa == ab; na = db; nb = da;
			met = met + ma + mb;
		end else stops = stops + 1;
	end
	if (met < 1000 || stops < 1000) begin bad = bad + 1; $display("FAIL the bench did not do its work: %0d meetings, %0d stops", met, stops); end
	if (bad == 0) $display("PASS %0d clocks, %0d reads of a word being written, %0d stopped", n, met, stops);
	$finish;
end
endmodule
