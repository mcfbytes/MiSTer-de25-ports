// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/*_ram.sh: the three RAMs of rtl/ram.sv in their DE25 form beside the text's own behavioural model (its VERILATOR
// branch). A port's read is compared only where the DE10's altsyncram defines it.
`timescale 1ns/1ps
module taito_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer i, s = 7, wrong = 0, checks = 0;
reg wa = 0, wb = 0; reg [5:0] aa = 0, ab = 0; reg [7:0] da = 0, db = 0; reg [15:0] dm = 0; reg ln = 1, un = 1;
wire [7:0] qa_n, qb_n, qa_o, qb_o, qs_n, qs_o; wire [15:0] qm_n, qm_o;
dualport_ram_unreg #(8, 6) n2(.clock_a(clk), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(qa_n), .clock_b(clk), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(qb_n));
dualport_ram_unreg_de10 #(8, 6) o2(.clock_a(clk), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(qa_o), .clock_b(clk), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(qb_o));
singleport_ram #(8, 6) n1(.clock(clk), .wren(wa), .address(aa), .data(da), .q(qs_n));
singleport_ram_de10 #(8, 6) o1(.clock(clk), .wren(wa), .address(aa), .data(da), .q(qs_o));
m68k_ram #(6) nm(.clock(clk), .we_lds_n(ln), .we_uds_n(un), .address(aa), .data(dm), .q(qm_n));
m68k_ram_de10 #(6) om(.clock(clk), .we_lds_n(ln), .we_uds_n(un), .address(aa), .data(dm), .q(qm_o));
task cmp(input [15:0] n, input [15:0] o, input [8*8:1] w); begin
	checks = checks + 1; if (n !== o) begin wrong = wrong + 1; if (wrong < 8) $display("FAIL %0s %h %h at %0t", w, n, o, $time); end
end endtask
reg ca, cb, cs, cl, cu;
initial begin
	// every word written first, through port A
	for (i = 0; i < 64; i = i + 1) begin @(negedge clk); wa = 1; aa = i; da = i * 3; ln = 0; un = 0; dm = i * 513; end
	@(negedge clk); wa = 0; ln = 1; un = 1;
	for (i = 0; i < 20000; i = i + 1) begin
		@(negedge clk);
		wa = ($random(s) & 3) == 0; wb = ($random(s) & 3) == 0; aa = $random(s); ab = $random(s); da = $random(s); db = $random(s);
		ln = ($random(s) & 3) != 0; un = ($random(s) & 3) != 0; dm = $random(s);
		if (wa && wb && aa == ab) wb = 0;
		// port A after its own write gives the new word on the DE10 (the dual-port); across ports a clash is left out
		ca = !(wb && aa == ab); cb = !(wa && aa == ab); cs = !wa; cl = 1; cu = 1;   // the 68000's RAM gives the new byte, as the model
		@(posedge clk); #1;
		if (ca) cmp(qa_n, qa_o, "dual a");
		if (cb) cmp(qb_n, qb_o, "dual b");
		if (cs) cmp(qs_n, qs_o, "single");
		if (cl) cmp(qm_n[7:0], qm_o[7:0], "68k low");
		if (cu) cmp(qm_n[15:8], qm_o[15:8], "68k high");
	end
	if (wrong == 0 && checks > 60000) $display("%0d checks\nPASS taito_ram", checks); else $display("FAIL taito_ram: %0d wrong of %0d", wrong, checks);
	$finish;
end
endmodule
