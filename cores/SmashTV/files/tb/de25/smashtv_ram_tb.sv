// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/smashtv_ram.sh: the frame buffer's dpram_tdp, DE25 form, beside what upstream's altsyncram is set to: q one clock after the
// address, a port's own write read back as the new data (NEW_DATA_NO_NBE_READ), the other port's write of that clock as OLD_DATA.
`timescale 1ps/1ps
module smashtv_ram_tb;
parameter integer AW = 6, N = 60000, SEED = 3;
reg fclk = 0, clk = 0; reg [1:0] q4 = 0;
initial forever begin #5174 fclk = 1; q4 = q4 + 2'd1; if (q4 == 0) clk = 1; if (q4 == 2) clk = 0; #5174 fclk = 0; end
integer s = SEED, i, wrong = 0, seen = 0, clash = 0, mixed = 0, own = 0;
reg [AW-1:0] aa = 0, ba = 0; reg [11:0] ad = 0, bd = 0; reg aw = 0, bw = 0; wire [11:0] qa, qb;
reg [11:0] m [0:(1<<AW)-1], ra, rb; reg [(1<<AW)-1:0] known = 0; reg ka = 0, kb = 0;
dpram_tdp #(.AW(AW), .DW(12)) dut(.clk_ram(fclk), .clk(clk), .addr_a(aa), .din_a(ad), .we_a(aw), .q_a(qa), .addr_b(ba), .din_b(bd), .we_b(bw), .q_b(qb));
always @(posedge clk) begin
	if (ka && qa !== ra) begin wrong = wrong + 1; if (wrong < 6) $display("FAIL port A %h, wanted %h at %0t", qa, ra, $time); end
	if (kb && qb !== rb) begin wrong = wrong + 1; if (wrong < 6) $display("FAIL port B %h, wanted %h at %0t", qb, rb, $time); end
	seen = seen + ka + kb;
	ka = known[aa] | aw; kb = known[ba] | bw;
	ra = aw ? ad : m[aa]; rb = bw ? bd : m[ba];
	if (aa == ba && (aw ^ bw) && known[aa]) mixed = mixed + 1;
	own = own + aw + bw;
	if (aa == ba && aw && bw) begin clash = clash + 1; known[aa] = 0; end            // undefined on the DE10: not judged
	else begin if (aw) begin m[aa] = ad; known[aa] = 1; end if (bw) begin m[ba] = bd; known[ba] = 1; end end
	#1000;                                                                              // as after a register
	aa = $random(s); ba = (($random(s) & 3) == 0) ? aa : (($random(s) & 3) == 0) ? aa ^ 1 : $random(s);
	ad = $random(s); bd = $random(s); aw = $random(s); bw = ($random(s) & 3) == 0;
	i = i + 1;
end
initial begin
	i = 0; wait (i == N);
	$display("%0d reads compared, %0d own writes, %0d with the other port writing the same word, %0d double writes not judged", seen, own, mixed, clash);
	if (wrong == 0 && seen > N && mixed > N / 20) $display("PASS smashtv_ram"); else $display("FAIL smashtv_ram: %0d wrong", wrong);
	$finish;
end
endmodule
