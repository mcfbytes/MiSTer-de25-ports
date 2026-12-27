// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/vb_ram.sh: de25/rtl/cache_ram_a5.sv beside the DE10's rtl/Mem/cache_ram.v (modules renamed *_de10) on Intel's
// altsyncram model, on one random stream. A bit the DE10's memory leaves undefined (x) is not compared, but counted.
`timescale 1ns/1ps
module vb_ram_tb;
parameter AW = 7;
parameter DW = 16;
parameter N  = 40000;
parameter EVEN = " ", EVEN_HEX = " ", ODD = " ", ODD_HEX = " ";

reg clk = 0;
always #5 clk = ~clk;
integer s = 1, n = 0, diffs = 0, undef = 0, compared = 0, hits = 0, own = 0;
reg  [AW-1:0] aa = 0, ab = 0;
reg           wa = 0, wb = 0;
reg  [DW-1:0] da = 0, db = 0;
wire [DW-1:0] sn, so, an, ao, bn, bo;
cache_ram         #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW)) s_n(.clk_i(clk), .addr_i(aa), .wren_i(wa), .wdata_i(da), .q_o(sn));
cache_ram_de10    #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW)) s_o(.clk_i(clk), .addr_i(aa), .wren_i(wa), .wdata_i(da), .q_o(so));
cache_ram_dp      #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW)) d_n(.clk_i(clk), .addr_a_i(aa), .wren_a_i(wa), .wdata_a_i(da), .q_a_o(an),
	.addr_b_i(ab), .wren_b_i(wb), .wdata_b_i(db), .q_b_o(bn));
cache_ram_dp_de10 #(.ADDR_WIDTH(AW), .DATA_WIDTH(DW)) d_o(.clk_i(clk), .addr_a_i(aa), .wren_a_i(wa), .wdata_a_i(da), .q_a_o(ao),
	.addr_b_i(ab), .wren_b_i(wb), .wdata_b_i(db), .q_b_o(bo));

// the two luma tables: the .hex here against the .mif on the DE10, every word
reg  [9:0] ia = 0;
wire [7:0] en, eo, on, oo;
cache_ram      #(.ADDR_WIDTH(10), .DATA_WIDTH(8), .MEM_INIT_FILE(EVEN), .SIM_INIT_FILE(EVEN_HEX)) e_n(.clk_i(clk), .addr_i(ia), .wren_i(1'b0), .wdata_i(8'd0), .q_o(en));
cache_ram_de10 #(.ADDR_WIDTH(10), .DATA_WIDTH(8), .MEM_INIT_FILE(EVEN), .SIM_INIT_FILE(EVEN_HEX)) e_o(.clk_i(clk), .addr_i(ia), .wren_i(1'b0), .wdata_i(8'd0), .q_o(eo));
cache_ram      #(.ADDR_WIDTH(10), .DATA_WIDTH(8), .MEM_INIT_FILE(ODD), .SIM_INIT_FILE(ODD_HEX)) o_n(.clk_i(clk), .addr_i(ia), .wren_i(1'b0), .wdata_i(8'd0), .q_o(on));
cache_ram_de10 #(.ADDR_WIDTH(10), .DATA_WIDTH(8), .MEM_INIT_FILE(ODD), .SIM_INIT_FILE(ODD_HEX)) o_o(.clk_i(clk), .addr_i(ia), .wren_i(1'b0), .wdata_i(8'd0), .q_o(oo));

task cmp(input [2:0] port, input [DW-1:0] a, input [DW-1:0] o);
	integer i, bad;
	begin
		bad = 0;
		for (i = 0; i < DW; i = i + 1) if (o[i] === 1'bx) undef = undef + 1; else begin compared = compared + 1; if (a[i] !== o[i]) bad = 1; end
		if (bad) begin diffs = diffs + 1; if (diffs < 5) $display("access %0d port %0d: %h, the DE10 %h", n, port, a, o); end
	end
endtask

integer tab_bad = 0, nonzero = 0;
initial begin
	repeat (4) @(posedge clk);
	for (n = 0; n < N; n = n + 1) begin
		@(negedge clk);
		wa <= $random(s); wb <= ($random(s) & 3) == 0; da <= {$random(s), $random(s)}; db <= {$random(s), $random(s)};
		aa <= ($random(s) & 1) ? $random(s) & 31 : $random(s); ab <= ($random(s) & 1) ? $random(s) & 31 : $random(s);
		#1;
		if (wa && wb && aa == ab) wb = 0;      // two writes to one word: undefined on both boards
		hits = hits + (aa == ab && (wa || wb)); own = own + wa + wb;
		@(posedge clk); #4;
		cmp(0, sn, so); cmp(1, an, ao); cmp(2, bn, bo);
	end
	for (n = 0; n < 1024; n = n + 1) begin
		@(negedge clk); ia = n; @(posedge clk); #4;
		if (en !== eo || on !== oo || ^eo === 1'bx) tab_bad = tab_bad + 1;
		if (eo != 0 || oo != 0) nonzero = nonzero + 1;
	end
	$display("%0s: %0d x %0d: %0d differences, %0d bits compared, %0d undefined on the DE10, %0d writes, %0d meetings of the ports; luma tables: %0d of 1024 words differ, %0d not zero",
		(diffs == 0 && tab_bad == 0 && nonzero > 900 && compared > 100 * undef / 20 && hits > 100) ? "PASS" : "FAIL", 1 << AW, DW, diffs, compared, undef, own, hits, tab_bad, nonzero);
	$finish;
end
endmodule
