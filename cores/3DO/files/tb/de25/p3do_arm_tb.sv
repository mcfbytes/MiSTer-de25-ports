// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  p3do_arm_tb.sv -- bench of the ARM60 in the DE25 build beside upstream's (p3do_arm.sh)
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================

// ARM6_CORE with MISTER_DE25 beside ARM6_CORE_UP, upstream's text with its own register file for simulators. Both run the
// same random instructions, with interrupts, and must agree on every output, the mode and the status register, each clock.
`timescale 1ns/1ps
module p3do_arm_tb;
parameter integer N = 1000000;         // bus cycles

reg clk = 0;
always #5 clk = ~clk;
reg         rst_n = 0, nres = 0, nfiq = 1, nirq = 1, ph1 = 0, ph2 = 0;
reg  [31:0] di = 32'hE1A00000;
wire [31:0] a, d, ua, ud;
wire  [6:0] c, uc;
ARM6_CORE    dut (.CLK(clk), .RST_N(rst_n), .EN(1'b1), .BIGEND(1'b1), .CE_R(ph1), .CE_F(ph2), .nRESET(nres), .nFIQ(nfiq), .nIRQ(nirq),
	.EDI(32'd0), .A(a), .DI(di), .DO(d), .nRW(c[0]), .nWB(c[1]), .nMREQ(c[2]), .SEQ(c[3]), .nOPC(c[4]), .nTRANS(c[5]), .LOCK(c[6]), .DBE(1'b1));
ARM6_CORE_UP up  (.CLK(clk), .RST_N(rst_n), .EN(1'b1), .BIGEND(1'b1), .CE_R(ph1), .CE_F(ph2), .nRESET(nres), .nFIQ(nfiq), .nIRQ(nirq),
	.EDI(32'd0), .A(ua), .DI(di), .DO(ud), .nRW(uc[0]), .nWB(uc[1]), .nMREQ(uc[2]), .SEQ(uc[3]), .nOPC(uc[4]), .nTRANS(uc[5]), .LOCK(uc[6]), .DBE(1'b1));

integer cyc = 0, errors = 0, n_int = 0, seen = 0;
reg [31:0] modes = 0;
always @(negedge clk) if (rst_n) begin
	if ({a, d, c, dut.RB_MODE, dut.CPSR} !== {ua, ud, uc, up.RB_MODE, up.CPSR}) begin
		errors++;
		if (errors < 6) $display("FAIL cycle %0d: A %h DO %h ctl %b mode %h CPSR %h, upstream %h %h %b %h %h", cyc, a, d, c, dut.RB_MODE, dut.CPSR, ua, ud, uc, up.RB_MODE, up.CPSR);
	end
	if (dut.DECI.DPCTL.SHCTL > 3'd4) begin errors++; $display("FAIL cycle %0d: Decode gives a shifter code outside the five", cyc); end
	if (ph2) begin modes[up.CPSR.M] = 1; if (up.DECI.PSRCTL == ARM6_PKG::PSRC_INT) begin n_int++; seen |= up.FIQ_PEND ? 1 : up.IRQ_PEND ? 2 : 4; end end
end

function automatic [31:0] insn();
	reg [31:0] i;
	i = $urandom;
	if ($urandom % 8 != 0) i[31:28] = 4'hE;
	case ($urandom % 16)
		0: i = {i[31:28], 4'hF, i[23:0]};                               // SWI
		1: i = {i[31:28], 28'h129F000} | ($urandom % 16);               // MSR CPSR, Rm
		2: i = {i[31:28], 28'h328F000} | ($urandom & 32'hFF);           // MSR CPSR flags, #imm
		3: i = {i[31:28], 28'h10F0000} | (($urandom % 15) << 12);       // MRS
		4: i = {i[31:28], 28'h1B0F00E};                                 // MOVS PC, LR: back to the mode of the SPSR
		5: i = {i[31:28], 28'h3A00010} | (($urandom % 4) << 0);         // MOV R0, #10..13h: the mode number of the next MSR
		6: i = {i[31:28], 28'h129F000};                                 // MSR CPSR, R0
		default: ;
	endcase
	return i;
endfunction
initial begin
	repeat (4) @(posedge clk); #1; rst_n = 1;
	for (cyc = 0; cyc < N; cyc++) begin
		nres = cyc > 8 && ($urandom % 20000 != 0);
		if ($urandom % 40 == 0) nfiq = ~nfiq;
		if ($urandom % 30 == 0) nirq = ~nirq;
		ph1 = 1; ph2 = 0; @(posedge clk); #1;
		di = insn(); ph1 = 0; repeat ($urandom % 3) begin @(posedge clk); #1; end
		ph2 = 1; @(posedge clk); #1; ph2 = 0; repeat ($urandom % 2) begin @(posedge clk); #1; end
	end
	$display("%s p3do_arm: %0d bus cycles, %0d errors, %0d exception steps (FIQ, IRQ, SWI seen: %b), modes seen %b",
		errors == 0 && n_int > N/200 && seen == 7 ? "PASS" : "FAIL", N, errors, n_int, 3'(seen), modes[31:16]);
	$finish;
end
endmodule
