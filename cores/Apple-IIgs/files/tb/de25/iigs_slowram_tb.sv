// SPDX-License-Identifier: GPL-3.0-or-later
// The slow RAM: de25/rtl/bram_a5.sv on clk_sys alone, as rtl/iigs.sv connects it under MISTER_DE25, against a two-clock RAM
// with port enables as upstream's altsyncram has them, with Apple-IIgs.sv's ce_pix. Also a second pair on one clock with both
// ports writing and both enables moving.
`timescale 1ps/1ps
module ref_bram #(parameter AW = 8) (
	input logic clock_a, enable_a, wren_a, clock_b, enable_b, wren_b, input logic [AW-1:0] address_a, address_b,
	input logic [7:0] data_a, data_b, output logic [7:0] q_a = 0, q_b = 0
);
logic [7:0] mem [0:2**AW-1];
initial for (int i = 0; i < 2**AW; i++) mem[i] = 0;
always @(posedge clock_a) if (enable_a) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= wren_a ? data_a : mem[address_a];
end
always @(posedge clock_b) if (enable_b) begin
	if (wren_b) mem[address_b] <= data_b;
	q_b <= wren_b ? data_b : mem[address_b];
end
endmodule

module iigs_slowram_tb;
localparam int AW = 8;
bit clk_vid = 0, clk_sys = 0;
int tick = 0, errors = 0, seen = 0, both = 0;
initial forever begin
	clk_vid = 1; if (tick % 2 == 0) clk_sys = 1; else clk_sys = 0;
	tick++;
	#17460 clk_vid = 0; #17460;
end
function automatic void err(string s);
	errors++;
	if (errors <= 10) $display("FAIL %s at %0t ps", s, $time);
endfunction

// Apple-IIgs.sv's pixel enable
logic sys_tgl_ce = 0, sys_tgl_v = 0, ce_pix = 0;
always @(posedge clk_sys) sys_tgl_ce <= ~sys_tgl_ce;
always @(posedge clk_vid) begin sys_tgl_v <= sys_tgl_ce; ce_pix <= sys_tgl_ce != sys_tgl_v; end
always @(negedge clk_vid) if (ce_pix && tick > 8 && tick % 2 != 0) err("a clk_vid edge that sees ce_pix is not clk_sys's");

logic [AW-1:0] aa = 0, ab = 0, xa = 0, xb = 0; logic [7:0] da = 0, xda = 0, xdb = 0;
logic ea = 0, wa = 0, xea = 0, xeb = 0, xwa = 0, xwb = 0;
wire [7:0] qa, qb, ra, rb, xqa, xqb, xra, xrb;
bram #(.width_a(8), .widthad_a(AW)) dut (.clock_a(clk_sys), .address_a(aa), .data_a(da), .enable_a(ea), .wren_a(wa), .q_a(qa),
	.clock_b(clk_sys), .address_b(ab), .data_b(8'd0), .enable_b(1'b1), .wren_b(1'b0), .q_b(qb));
ref_bram #(AW) rf (.clock_a(clk_sys), .address_a(aa), .data_a(da), .enable_a(ea), .wren_a(wa), .q_a(ra),
	.clock_b(clk_vid), .address_b(ab), .data_b(8'd0), .enable_b(ce_pix), .wren_b(1'b0), .q_b(rb));
bram #(.width_a(8), .widthad_a(AW)) dut2 (.clock_a(clk_sys), .address_a(xa), .data_a(xda), .enable_a(xea), .wren_a(xwa), .q_a(xqa),
	.clock_b(clk_sys), .address_b(xb), .data_b(xdb), .enable_b(xeb), .wren_b(xwb), .q_b(xqb));
ref_bram #(AW) rf2 (.clock_a(clk_sys), .address_a(xa), .data_a(xda), .enable_a(xea), .wren_a(xwa), .q_a(xra),
	.clock_b(clk_sys), .address_b(xb), .data_b(xdb), .enable_b(xeb), .wren_b(xwb), .q_b(xrb));

// the video address moves on clk_vid with ce_pix, the CPU's on clk_sys. A read of the word the other port writes is not
// defined on either board, so the stimulus keeps the two addresses apart then
always @(posedge clk_vid) if (ce_pix) ab <= AW'($urandom);
always @(posedge clk_sys) begin
	automatic logic [AW-1:0] n = AW'($urandom), m = AW'($urandom);
	aa <= {n[AW-1:1], 1'b0}; da <= 8'($urandom); ea <= $urandom % 4 != 0; wa <= $urandom % 3 == 0;
	xa <= n; xb <= (m == n) ? ~m : m; xda <= 8'($urandom); xdb <= 8'($urandom);
	xea <= $urandom % 3 != 0; xeb <= $urandom % 3 != 0; xwa <= $urandom % 3 == 0; xwb <= $urandom % 3 == 0;
end
bit clash = 0;
always @(posedge clk_sys) clash <= ea && wa && aa == ab;
always @(negedge clk_vid) if (tick > 8) begin
	seen++;
	if (qa != ra) err("port A");
	if (clash) both++; else if (qb != rb) err("port B");
	if (xqa != xra) err("port A, one clock");
	if (xqb != xrb) err("port B, one clock");
end
initial begin
	#(64'd17460 * 2 * 400000);
	if (both == 0) err("the clash of the two ports never came");
	$display("%s: slow RAM, %0d samples, %0d with both ports on one word, errors %0d", errors == 0 ? "PASS" : "FAIL", seen, both, errors);
	$finish;
end
endmodule
