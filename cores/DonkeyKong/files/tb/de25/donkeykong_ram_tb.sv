// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/dkong_ram_a5.sv beside a model of rtl/dpram.vhd (both ports with enables, on one clock). A word one port writes
// is kept away from the other port in that clock: rtl/dpram.vhd sets no mixed-port mode, so that answer is undefined.
`timescale 1ns/1ps
module donkeykong_ram_tb;
reg clk = 0; always #20 clk = ~clk;
reg ea = 1, eb = 1, wa = 0, wb = 0; reg [7:0] aa = 0, ab = 0, da = 0, db = 0;
wire [7:0] qa, qb, xa, xb;
dpram #(8,8) r(.clock_a(clk), .clock_b(clk), .enable_a(ea), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(xa),
	.enable_b(eb), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(xb));
dkong_dpram_a5 #(.AW(8), .DW(8)) d(.clock(clk), .enable_a(ea), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(qa),
	.enable_b(eb), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(qb));
int unsigned n = 0, da_n = 0, db_n = 0, held = 0;
always @(negedge clk) begin
	logic [7:0] x, y;
	if (n > 2) begin if (xa !== qa) da_n++; if (xb !== qb) db_n++; if (!ea || !eb) held++; end
	n++;
	ea = $urandom % 4 != 0; eb = $urandom % 4 != 0; wa = $urandom % 3 == 0; wb = $urandom % 3 == 0;
	x = 8'($urandom % 24); y = 8'($urandom % 24);
	if (x == y && ((wa && ea) || (wb && eb))) y = x + 8'd32;
	aa = x; ab = y; da = 8'($urandom); db = 8'($urandom);
end
initial begin
	repeat (400000) @(posedge clk);
	$display("%s donkeykong_ram: %0d cycles; differ: port A %0d, port B %0d (%0d cycles with a port held)",
		da_n + db_n == 0 && held > 1000 ? "PASS" : "FAIL", n, da_n, db_n, held);
	$finish;
end
endmodule
