// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/ngpc_ram.sh: one shape of de25/rtl/ngpc_ram_a5.sv (dut) beside the module it stands for (ref), as upstream's
// own simulation text or its altsyncram (X = 1) has it. A word both ports write, or one reads as the other writes it, is not defined and not compared.
// X = 1: nor is the lane a write masks (NEW_DATA_NO_NBE_READ).
`timescale 1ns/1ps
module ngpc_ram_tb;
parameter integer AW = 8, DW = 16, BE = 1, N = 200000, SEED = 1, X = 0;
localparam NB = BE ? DW/8 : 1;
reg clk = 0; always #5 clk = ~clk;
integer s = SEED, i, k, bad = 0, seen = 0;
reg  [AW-1:0] aa = 0, ab = 0, aa_q = 0, ab_q = 0;
reg           wa = 0, wb = 0, clash_a = 1, clash_b = 1;
reg  [NB-1:0] ba = 0, bb = 0;
reg  [DW-1:0] da = 0, db = 0, ma = 0, mb = 0;
wire [DW-1:0] qa, qb, ra, rb;
generate if (BE != 0) begin : g
	cache_ram_dp_be     #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW)) dut(.clk_i(clk), .addr_a_i(aa), .wren_a_i(wa), .be_a_i(ba), .wdata_a_i(da),
		.q_a_o(qa), .addr_b_i(ab), .wren_b_i(wb), .be_b_i(bb), .wdata_b_i(db), .q_b_o(qb));
	cache_ram_dp_be_ref #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW)) ref_(.clk_i(clk), .addr_a_i(aa), .wren_a_i(wa), .be_a_i(ba), .wdata_a_i(da),
		.q_a_o(ra), .addr_b_i(ab), .wren_b_i(wb), .be_b_i(bb), .wdata_b_i(db), .q_b_o(rb));
end else begin : g
	cache_ram_dp     #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW)) dut(.clk_i(clk), .addr_a_i(aa), .wren_a_i(wa), .wdata_a_i(da),
		.q_a_o(qa), .addr_b_i(ab), .wren_b_i(wb), .wdata_b_i(db), .q_b_o(qb));
	cache_ram_dp_ref #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW)) ref_(.clk_i(clk), .addr_a_i(aa), .wren_a_i(wa), .wdata_a_i(da),
		.q_a_o(ra), .addr_b_i(ab), .wren_b_i(wb), .wdata_b_i(db), .q_b_o(rb));
end endgenerate
initial begin
	for (i = 0; i < N; i = i + 1) begin
		@(negedge clk);
		if (i > 0) begin
			if (!clash_a) begin seen = seen + 1; if ((qa ^ ra) & ~ma) bad = bad + 1; else if (^((qa ^ ra) | ma) === 1'bx) bad = bad + 1; end
			if (!clash_b) begin seen = seen + 1; if ((qb ^ rb) & ~mb) bad = bad + 1; else if (^((qb ^ rb) | mb) === 1'bx) bad = bad + 1; end
			if (bad > 0 && bad < 4) $display("%0t: a %h q %h ref %h; b %h q %h ref %h", $time, aa, qa, ra, ab, qb, rb);
		end
		aa = $random(s); ab = $random(s); if (($random(s) & 7) == 0) ab = aa;
		wa = $random(s); wb = $random(s); ba = $random(s); bb = $random(s);
		da = {$random(s), $random(s), $random(s)}; db = {$random(s), $random(s), $random(s)};
		if (aa == ab && wa && wb) wb = 0;             // two writes to one word: never made here
		clash_a = (aa == ab) && wb; clash_b = (aa == ab) && wa;
		for (k = 0; k < DW; k = k + 1) begin ma[k] = X && BE && wa && !ba[k/8]; mb[k] = X && BE && wb && !bb[k/8]; end
	end
	if (bad == 0 && seen > N) $display("PASS ngpc_ram %0dx%0d be %0d: %0d reads", 1 << AW, DW, BE, seen);
	else $display("FAIL ngpc_ram %0dx%0d be %0d: %0d of %0d", 1 << AW, DW, BE, bad, seen);
	$finish;
end
endmodule
