// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/dpram_a5.sh. Inputs change after a falling edge, results are read on the next one: read data is one clock late,
// a port's own write reads back, contents come from the file, and a write past the file's depth touches nothing.
`timescale 1ns/1ps
module tb;
reg clk = 0;
always #5 clk = ~clk;
integer errors = 0, checks = 0;
dpram_check #(.INIT(0), .WR("-")) plain(clk);
dpram_check #(.INIT(1), .WR("B")) wr_b(clk);
dpram_check #(.INIT(1), .WR("A")) wr_a(clk);
initial begin
	#2000000;
	if (checks < 200000) begin $display("FAIL only %0d checks", checks); errors = errors + 1; end
	$display("END %0d checks, %0d errors", checks, errors);
	$finish;
end
endmodule

module dpram_check #(parameter INIT = 0, parameter WR = "B") (input wire clk);
localparam N = INIT ? 48 : 64;             // words of the RAM; the address reaches 64
reg  [5:0] aa = 0, ab = 0;
reg  [7:0] da = 0, db = 0;
reg        wa = 0, wb = 0;
wire [7:0] qa, qb;
generate
if (INIT) begin : g
	dpram #(.ADDRWIDTH(6), .NUMWORDS(48), .MEM_INIT_FILE("contents"), .INIT_WR(WR)) dut (.clock(clk),
		.address_a(aa), .data_a(da), .wren_a(wa), .q_a(qa), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(qb));
end else begin : g
	dpram #(.ADDRWIDTH(6)) dut (.clock(clk),
		.address_a(aa), .data_a(da), .wren_a(wa), .q_a(qa), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(qb));
end
endgenerate

reg [7:0] mem [0:63];
reg [7:0] ea, eb;
reg       va = 0, vb = 0;
integer   i, n = 0;
initial for (i = 0; i < 64; i = i + 1) mem[i] = 8'd37 * i[7:0] + 8'd5;

always @(posedge clk) begin                 // the model, on the inputs as the edge finds them
	ea = wa ? da : mem[aa];
	eb = wb ? db : mem[ab];
	va = (n > 64) && (aa < N) && !(wb && ab == aa);
	vb = (n > 64) && (ab < N) && !(wa && aa == ab);
	if (INIT && WR == "B") begin eb = 0; vb = 1; ea = mem[aa]; va = (aa < N) && !(wb && ab == aa); end
	if (INIT && WR == "A") begin ea = 0; va = 1; eb = mem[ab]; vb = (ab < N) && !(wa && aa == ab); end
	if (wa && aa < N && !(INIT && WR == "B")) mem[aa] = da;
	if (wb && ab < N && !(INIT && WR == "A")) mem[ab] = db;
end

always @(negedge clk) begin
	if (va) begin
		tb.checks = tb.checks + 1;
		if (qa !== ea) begin tb.errors = tb.errors + 1; if (tb.errors < 20) $display("FAIL %m a %h: %h, wanted %h", aa, qa, ea); end
	end
	if (vb) begin
		tb.checks = tb.checks + 1;
		if (qb !== eb) begin tb.errors = tb.errors + 1; if (tb.errors < 20) $display("FAIL %m b %h: %h, wanted %h", ab, qb, eb); end
	end
	#1;
	aa = $random; da = $random; wa = ($random & 3) == 0;
	ab = ($random & 7) ? $random : aa; db = $random; wb = ($random & 3) == 0;
	if (wa && wb && aa == ab) wb = 0;
	if (!INIT && n < 64) begin aa = n; da = 8'd37 * n + 8'd5; wa = 1; wb = 0; end
	n = n + 1;
end
endmodule
