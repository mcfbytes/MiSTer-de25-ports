// SPDX-License-Identifier: GPL-3.0-or-later
// int_pipe.sv's adders in EX (ADD to DT, DIV1, the magnitude compares), the DE25's text (alu_new) against the DE10's
module aw_alu_tb;
import int_pipe_pkg::*;
alu_op_t op; reg [31:0] a, b; reg t, m, q;
wire [31:0] r0, r1, d0, d1; wire w0, w1, v0, v1, c0, c1; wire [32:0] dw0, dw1;
alu_old u0 (.op(op), .ex_a(a), .ex_b(b), .ex_t(t), .div_add(m ^ q), .r(r0), .we(w0), .v(v0), .c(c0), .dw(dw0));
alu_new u1 (.op(op), .ex_a(a), .ex_b(b), .ex_t(t), .div_add(m ^ q), .r(r1), .we(w1), .v(v1), .c(c1), .dw(dw1));
alu_op_t ops [0:14] = '{ALU_ADD, ALU_ADDC, ALU_ADDV, ALU_SUB, ALU_SUBC, ALU_SUBV, ALU_NEG, ALU_NEGC, ALU_DT, ALU_DIV1, ALU_CMP_HS, ALU_CMP_GE, ALU_CMP_HI, ALU_CMP_GT, ALU_AND};
function automatic [31:0] pick(input [31:0] x, input [2:0] k);
	case (k) 0: pick = 0; 1: pick = 32'hffffffff; 2: pick = 32'h80000000; 3: pick = 32'h7fffffff; 4: pick = x & 3; default: pick = x; endcase
endfunction
integer i, bad = 0; reg [31:0] r;
initial begin
	for (i = 0; i < 3000000; i = i + 1) begin
		r = $urandom; op = ops[i % 15]; a = pick($urandom, r[2:0]); b = r[7:4] == 0 ? a : pick($urandom, r[10:8]); {t, m, q} = r[13:11]; #1;
		if (r0 !== r1 || w0 !== w1 || (w0 && v0 !== v1) || c0 !== c1 || dw0 !== dw1) bad = bad + 1;
	end
	$display("%s alu: %0d cases, %0d differ", bad ? "FAIL" : "PASS", i, bad); $finish;
end
endmodule
