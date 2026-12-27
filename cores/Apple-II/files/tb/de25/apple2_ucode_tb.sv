// SPDX-License-Identifier: GPL-3.0-or-later
// jt6805_ctrl with its microcode in block RAM against upstream's, in lockstep (tb/de25/apple2_bench.sh ucode).
// The one difference allowed: in the clock in which the reset rises the new outputs are a clock late, but `wr` is 0.
`timescale 1ns/1ps
module apple2_ucode_tb;
reg clk = 0; always #35 clk = ~clk;
reg rst = 1, cen = 0, i = 1, irq = 0, tirq = 0;
reg [12:0] md = 0;
wire [2:0] iv0, iv1; wire [31:0] o0, o1;
`define OUTS(o) .branch(o[0]), .brlatch(o[1]), .fetch(o[2]), .inc_pc(o[3]), .md_shift(o[4]), .op0inv(o[5]), .stop(o[6]), .wr(o[7]), \
	.brt_sel(o[9:8]), .carry_sel(o[11:10]), .ea_sel(o[13:12]), .opnd_sel(o[15:14]), .ld_sel(o[18:16]), .alu_sel(o[22:19]), \
	.cc_sel(o[26:23]), .rmux_sel(o[30:27])
old_jt6805_ctrl u0(.rst(rst), .clk(clk), .cen(cen), .md(md), .i(i), .irq(irq), .tirq(tirq), .iv(iv0), `OUTS(o0));
jt6805_ctrl     u1(.rst(rst), .clk(clk), .cen(cen), .md(md), .i(i), .irq(irq), .tirq(tirq), .iv(iv1), `OUTS(o1));
assign o0[31] = 0, o1[31] = 0;
integer n, bad = 0, moves = 0, seed = 6805; reg rst_q = 1; reg [11:0] last = 0;
initial begin
	repeat (4) @(posedge clk);
	for (n = 0; n < 1000000 && bad < 5; n = n + 1) begin
		@(posedge clk); #2;            // the inputs are registers of the same clock
		rst_q = rst;
		rst  = (n < 4) || ($random(seed) & 1023) == 0 || (rst && ($random(seed) & 3) != 0);
		cen  = ($random(seed) & 3) == 0;
		md   = $random(seed); i = $random(seed); irq = $random(seed); tirq = ($random(seed) & 7) == 0;
		#40;                           // just after the falling edge
		if (n > 8) begin
			if (rst && !rst_q) begin
				if (o1[7] !== 1'b0) begin bad = bad + 1; $display("FAIL %0d: wr in the first clock of a reset", n); end
			end else if (o0 !== o1 || iv0 !== iv1) begin
				bad = bad + 1; $display("FAIL %0d: %h %h, wanted %h %h (uaddr %h)", n, o1, iv1, o0, iv0, u0.uaddr);
			end
			if (u0.uaddr != last) moves = moves + 1;
			last = u0.uaddr;
		end
	end
	if (^o0[30:0] === 1'bx || moves < 10000) begin bad = bad + 1; $display("FAIL: no microcode ran (%0d moves)", moves); end
	if (bad == 0) $display("PASS %0d clocks, %0d microcode steps", n, moves);
	$finish;
end
endmodule
