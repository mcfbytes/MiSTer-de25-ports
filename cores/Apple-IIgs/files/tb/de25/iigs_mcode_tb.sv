// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/65C816/mcode.sv from block RAM against upstream's text (mcode_ref): every opcode and state, random enables, resets that
// fall between two clocks. X rows read 0 in both (--x-assign 0).
`timescale 1ps/1ps
module iigs_mcode_tb;
import P65C816_pkg::*;
bit clk = 0; always #35000 clk = ~clk;
logic rst_n = 0, en = 0; logic [7:0] ir = 0; logic [3:0] st = 0;
MCode_r m, r;
mcode     dut (.CLK(clk), .RST_N(rst_n), .EN(en), .IR(ir), .STATE(st), .M(m));
mcode_ref rf  (.CLK(clk), .RST_N(rst_n), .EN(en), .IR(ir), .STATE(st), .M(r));
int errors = 0, n = 0, nonzero = 0;
always @(negedge clk) begin
	n++;
	if (m != r) begin errors++; if (errors <= 10) $display("FAIL opcode %h state %0d: %h, not %h", ir, st, m, r); end
	if (r != 0) nonzero++;
end
initial begin
	repeat (4) @(posedge clk); #1000 rst_n = 1;
	for (int i = 0; i < 4096; i++) begin @(posedge clk) #1000 {ir, st} = 12'(i); en = 1; end
	repeat (200000) begin
		@(posedge clk) #1000 ir = 8'($urandom); st = 4'($urandom); en = $urandom % 3 != 0;
		if ($urandom % 50 == 0) begin #10000 rst_n = 0; if ($urandom % 2 == 0) #90000; rst_n = 1; end
	end
	if (nonzero < 100000) begin errors++; $display("FAIL the table is empty"); end
	$display("%s: microcode, %0d clocks, errors %0d", errors == 0 ? "PASS" : "FAIL", n, errors);
	$finish;
end
endmodule
