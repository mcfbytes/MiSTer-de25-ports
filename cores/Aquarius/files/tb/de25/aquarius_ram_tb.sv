// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/gen_dpram_a5.sv against a model of the DE10's altsyncram with rtl/gen_dpram.vhd's settings, both of the core's
// sizes: every output at every clock. The two ports never meet on one address in a clock that writes: undefined on both boards.
`timescale 1ns/1ps

module ram_case #(parameter AW = 10, parameter N = 200000, parameter SEED = 1) (input wire clk, output reg done, output integer errors);
localparam DW = 8;
reg  [AW-1:0] aa = 0, ab = 0;
reg  [DW-1:0] da = 0, db = 0;
reg           ea = 0, eb = 0, wa = 0, wb = 0;
wire [DW-1:0] qa, qb;
`ifdef AQ_PLANT
wire eb_dut = 1'b1;                         // a planted fault: port B ignores its enable
`else
wire eb_dut = eb;
`endif
gen_dpram #(AW, DW) dut(.address_a(aa), .address_b(ab), .clock_a(clk), .clock_b(clk), .data_a(da), .data_b(db),
	.enable_a(ea), .enable_b(eb_dut), .wren_a(wa), .wren_b(wb), .q_a(qa), .q_b(qb));

// altsyncram: BIDIR_DUAL_PORT, unregistered outputs, input clock enables, own write shown, contents 0
reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] ma = 0, mb = 0;
always @(posedge clk) begin
	if (ea) begin if (wa) begin mem[aa] <= da; ma <= da; end else ma <= mem[aa]; end
	if (eb) begin if (wb) begin mem[ab] <= db; mb <= db; end else mb <= mem[ab]; end
end

integer i, c = 0, run_a = 0, run_b = 0, s = SEED;
initial begin
	done = 0; errors = 0;
	for (i = 0; i < 2**AW; i = i + 1) begin mem[i] = 0; dut.ram.mem[i] = 0; end
end
// the enables come from the falling edge, in runs of 1 to 40 clocks, as ce_3m5 does in Aquarius.sv
always @(negedge clk) begin
	if (run_a == 0) begin ea <= ~ea; run_a <= $unsigned($random(s)) % 40; end else run_a <= run_a - 1;
	if (run_b == 0) begin eb <= ~eb; run_b <= $unsigned($random(s)) % 40; end else run_b <= run_b - 1;
end
reg [AW-1:0] na, nb;
always @(posedge clk) if (!done) begin
	if (c > 2 && (qa !== ma || qb !== mb)) begin
		if (errors < 5) $display("FAIL AW %0d clock %0d: a %h (%h) b %h (%h)", AW, c, qa, ma, qb, mb);
		errors = errors + 1;
	end
	// few addresses, so that written words are read back
	na = $unsigned($random(s)) % 24; nb = $unsigned($random(s)) % 24;
	if ($unsigned($random(s)) % 8 == 0) begin na = na + (2**AW - 24); nb = nb + (2**AW - 24); end
	if (na == nb) nb = nb ^ 1;
	aa <= na; ab <= nb;
	da <= $random(s); db <= $random(s);
	wa <= $unsigned($random(s)) % 3 == 0; wb <= $unsigned($random(s)) % 3 == 0;
	c = c + 1;
	if (c == N) done <= 1;
end
endmodule

module tb;
reg clk = 0;
always #8.73 clk = ~clk;
wire d0, d1;
integer e0, e1;
ram_case #(.AW(10), .SEED(11)) ram_1k(clk, d0, e0);
ram_case #(.AW(16), .SEED(23)) ram_64k(clk, d1, e1);
always @(posedge clk) if (d0 && d1) begin
	if (e0 + e1 == 0) $display("DONE 1K x 8 and 64K x 8, 200000 clocks each"); else $display("FAIL %0d and %0d errors", e0, e1);
	$finish;
end
endmodule
