// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/toaplan1_ram.sh: a5_toaplan1_dpram beside a model of the DE10's altsyncram (BIDIR, a clock enable a port, q not
// registered, new data on the port that writes). A word one port reads while the other writes it is not compared.
`timescale 1ns/1ps
module toaplan1_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer s = 1, i, wrong = 0, seen = 0, held = 0;
reg cen_a = 1, cen_b = 1, wa = 0, wb = 0; reg [3:0] aa = 0, ab = 0; reg [15:0] da = 0, db = 0;
wire [15:0] qa, qb;
reg [15:0] m [0:15]; reg [15:0] pa = 0, pb = 0; reg xa = 1, xb = 1;
a5_toaplan1_dpram #(.ABITS(4), .DW(16)) dut(.clock(clk), .cen_a(cen_a), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(qa),
	.cen_b(cen_b), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(qb));
always @(posedge clk) begin
	if (cen_a) begin pa <= wa ? da : m[aa]; xa <= !wa && wb && cen_b && aa == ab; end
	if (cen_b) begin pb <= wb ? db : m[ab]; xb <= !wb && wa && cen_a && aa == ab; end
	if (cen_a && wa) m[aa] <= da;
	if (cen_b && wb) m[ab] <= db;
end
initial begin
	for (i = 0; i < 16; i = i + 1) begin m[i] = 0; dut.ram.mem[i] = 0; end
	repeat (4) @(negedge clk);
	for (i = 0; i < 200000; i = i + 1) begin
		@(negedge clk);
		if (!xa) begin seen = seen + 1; if (qa !== pa) wrong = wrong + 1; if (!cen_a) held = held + 1; end
		if (!xb) begin seen = seen + 1; if (qb !== pb) wrong = wrong + 1; end
		cen_a = ($random(s) & 3) != 0; cen_b = ($random(s) & 3) != 0;
		aa = $random(s); ab = $random(s); da = $random(s); db = $random(s);
		wa = ($random(s) & 3) == 0; wb = ($random(s) & 3) == 0 && !(wa && aa == ab);
	end
	if (wrong == 0 && seen > 200000 && held > 10000) $display("PASS toaplan1_ram: %0d words compared", seen);
	else $display("FAIL toaplan1_ram: %0d wrong of %0d", wrong, seen);
	$finish;
end
endmodule
