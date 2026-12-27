// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/o2_bram_dp_a5.sv in lockstep with rtl/common/o2_bram_dp.sv's portable model (renamed ref_bram), on random
// traffic from both ports, for an empty RAM and one with a .mem file. A read of the word the other port writes is not compared.
`timescale 1ns/1ps
module pair #(parameter integer AW = 8, parameter integer DW = 8, parameter MEM = " ", parameter integer SEED = 1)
(input clk, output reg [31:0] bad, output reg [31:0] cmp);
	reg [AW-1:0] aa = 0, ab = 0; reg wa = 0, wb = 0; reg [DW-1:0] da = 0, db = 0;
	wire [DW-1:0] qa, qb, ra, rb;
	o2_bram_dp #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW), .SIM_INIT_FILE(MEM)) dut(.clk_i(clk), .addr_a_i(aa), .wren_a_i(wa),
		.wdata_a_i(da), .q_a_o(qa), .addr_b_i(ab), .wren_b_i(wb), .wdata_b_i(db), .q_b_o(qb));
	ref_bram #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW), .SIM_INIT_FILE(MEM)) dref(.clk_i(clk), .addr_a_i(aa), .wren_a_i(wa),
		.wdata_a_i(da), .q_a_o(ra), .addr_b_i(ab), .wren_b_i(wb), .wdata_b_i(db), .q_b_o(rb));
	integer s = SEED, n = 0; reg ca = 0, cb = 0;
	initial begin bad = 0; cmp = 0; end
	always @(negedge clk) begin
		if (ca) begin cmp = cmp + 1; if (qa !== ra) bad = bad + 1; end
		if (cb) begin cmp = cmp + 1; if (qb !== rb) bad = bad + 1; end
		n = n + 1;
		// the first pass reads every word through both ports, before anything is written
		if (n <= (1 << AW)) begin aa = n - 1; ab = ~aa; end
		else begin
			aa = $random(s); ab = ($random(s) & 3) == 0 ? aa : $random(s);
			wa = $random(s); wb = $random(s); da = $random(s); db = $random(s);
			if (wa && wb && aa == ab) wb = 0;
		end
		ca = !(wb && aa == ab); cb = !(wa && aa == ab);
	end
endmodule
module tb;
	reg clk = 0; always #10 clk = ~clk;
	wire [31:0] b0, b1, c0, c1;
	pair #(.AW(8), .DW(8), .SEED(3)) p0(clk, b0, c0);
	pair #(.AW(10), .DW(8), .MEM("rtl/roms/data0.mem"), .SEED(7)) p1(clk, b1, c1);
	initial begin
		#2000000;
		$display("empty RAM: %0d wrong of %0d; data0.mem: %0d wrong of %0d", b0, c0, b1, c1);
		if (b0 == 0 && b1 == 0 && c0 > 100000 && c1 > 100000) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule
