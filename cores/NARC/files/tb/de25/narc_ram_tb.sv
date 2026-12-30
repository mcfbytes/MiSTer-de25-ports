// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/narc_ram.sh: the frame buffer's sixteen banks and the palette, DE25 form, beside what upstream's altsyncram is set to: q one
// clock after the address, a port's own write read back as the new data (NEW_DATA_NO_NBE_READ), the other port's of that clock as OLD_DATA.
`timescale 1ps/1ps
module narc_ram_tb;
parameter integer AW = 6, N = 40000, SEED = 3;
localparam integer L = 16, W = 13;
reg fclk = 0, clk = 0; reg [1:0] q4 = 0;
initial forever begin #5174 fclk = 1; q4 = q4 + 2'd1; if (q4 == 0) clk = 1; if (q4 == 2) clk = 0; #5174 fclk = 0; end
integer s = SEED, i, k, wrong = 0, seen = 0, clash = 0, mixed = 0, half = 0, pal = 0;
reg [AW-1:0] aa = 0, ba = 0; reg [L*W-1:0] ad = 0, bd = 0; reg [L-1:0] aw = 0, bw = 0; wire [L*W-1:0] qa, qb;
reg [W-1:0] m [0:(L<<AW)-1], ra [0:L-1], rb [0:L-1]; reg [(L<<AW)-1:0] known = 0; reg [L-1:0] ka = 0, kb = 0;
smashtv_vram_array #(.DW(W), .SPLIT(1'b1), .NBANK(L), .RW(AW)) dut(.clk_ram(fclk), .clk(clk),
	.a_row(aa), .a_we(aw), .a_din(ad), .a_q(qa), .b_row(ba), .b_we(bw), .b_din(bd), .b_q(qb));
// the palette: port B never writes
wire [15:0] pa, pb; reg [15:0] pm [0:(1<<AW)-1], pra, prb; reg [(1<<AW)-1:0] pk = 0; reg pka = 0, pkb = 0;
dpram_tdp #(.AW(AW), .DW(16)) pdut(.clk(clk), .addr_a(aa), .din_a(ad[15:0]), .we_a(aw[0]), .q_a(pa), .addr_b(ba), .din_b(16'd0), .we_b(1'b0), .q_b(pb));
task bad(input [8*8:1] w); begin wrong = wrong + 1; if (wrong < 6) $display("FAIL port %0s at %0t", w, $time); end endtask
function [L-1:0] lanes(input integer d); case (d & 3) 0: lanes = 0; 1: lanes = 1 << $random(s) % 16; 2: lanes = 16'hFFFF; 3: lanes = $random(s); endcase endfunction
always @(posedge clk) begin
	for (k = 0; k < L; k = k + 1) begin
		if (ka[k] && qa[k*W +: W] !== ra[k]) bad("A");
		if (kb[k] && qb[k*W +: W] !== rb[k]) bad("B");
		seen = seen + ka[k] + kb[k];
		ka[k] = known[{aa, 4'd0} + k] | aw[k]; kb[k] = known[{ba, 4'd0} + k] | bw[k];
		ra[k] = aw[k] ? ad[k*W +: W] : m[{aa, 4'd0} + k]; rb[k] = bw[k] ? bd[k*W +: W] : m[{ba, 4'd0} + k];
	end
	if (aa == ba && |(aw ^ bw)) mixed = mixed + 1;
	if (aa == ba && |aw && |bw) half = half + 1;
	for (k = 0; k < L; k = k + 1) begin
		if (aa == ba && aw[k] && bw[k]) begin clash = clash + 1; known[{aa, 4'd0} + k] = 0; end        // undefined on the DE10: not judged
		else begin
			if (aw[k]) begin m[{aa, 4'd0} + k] = ad[k*W +: W]; known[{aa, 4'd0} + k] = 1; end
			if (bw[k]) begin m[{ba, 4'd0} + k] = bd[k*W +: W]; known[{ba, 4'd0} + k] = 1; end
		end
	end
	if (pka && pa !== pra) bad("pal CPU");
	if (pkb && pb !== prb) bad("pal pic");
	pal = pal + pka + pkb;
	pka = pk[aa] | aw[0]; pkb = pk[ba]; pra = aw[0] ? ad[15:0] : pm[aa]; prb = pm[ba];
	if (aw[0]) begin pm[aa] = ad[15:0]; pk[aa] = 1; end
	#1000;                                                                              // as after a register
	aa = $random(s); ba = (($random(s) & 3) == 0) ? aa : $random(s);
	for (k = 0; k < L*W; k = k + 32) begin ad = {ad, 32'd0} ^ $random(s); bd = {bd, 32'd0} ^ $random(s); end
	aw = lanes($random(s)); bw = lanes($random(s));
	i = i + 1;
end
initial begin
	i = 0; wait (i == N);
	$display("%0d words compared, %0d clocks with the other port writing the row, %0d with both, %0d double writes not judged, %0d palette words", seen, mixed, half, clash, pal);
	if (wrong == 0 && seen > 10 * N && mixed > N / 10 && half > N / 20 && pal > N) $display("PASS narc_ram"); else $display("FAIL narc_ram: %0d wrong", wrong);
	$finish;
end
endmodule
