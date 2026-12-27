// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/x68k_lock.sh regs: upstream's grpal and sprregs beside the port's, on random CPU writes and reads (40 MHz) and
// random video addresses (80 MHz). Video outputs are compared at each 80 MHz edge, the CPU's data at the 40 MHz edges.
`timescale 1ns/1ps
module x68k_lock_tb;
parameter N    = 200000;
parameter SEED = 1;
reg rclk = 0, sclk = 0, mid = 0;
always begin #6.25; mid = sclk; sclk = ~sclk; #0; #0; rclk = 1; #6.25; rclk = 0; end
task undef(input integer w); ; endtask
task both(input integer w); ; endtask
task same(input integer w); ; endtask
integer s = SEED, n = 0, checks = 0, diffs = 0, reads = 0, writes = 0;
function [31:0] rnd(input integer dummy);
	reg [31:0] a, b;
	begin a = $random(s); b = $random(s); rnd = {a[26:11], b[26:11]}; end
endfunction

reg         rstn = 0, gcs = 0, gmode = 0, skel = 0, hcomp = 0, rd = 0;
reg   [1:0] wr = 0;
reg  [23:0] ad = 0;
reg  [15:0] wd = 0;
reg   [7:0] nh = 0, nl = 0, nh2 = 0, nl2 = 0;
reg   [6:0] spr = 0;
wire  [15:0] urd, prd, usrd, psrd;
wire         uoe, poe, usoe, psoe;
wire  [63:0] upal, ppal;
wire [109:0] us, ps;
`define GP .cs(gcs), .addr(ad[8:1]), .wdat(wd), .rd(rd), .wr(wr), .gmode(gmode), .skel(skel), .palnoh(nh), .palnol(nl), .palnoh2(nh2), \
	.palnol2(nl2), .sclk(sclk), .sys_ce(1'b1), .vclk(rclk), .vid_ce(1'b1), .rstn(rstn)
u_grpal ug(`GP, .rdat(urd), .datoe(uoe), .palout(upal[15:0]), .palout2(upal[31:16]), .palout_even(upal[47:32]), .palout2_odd(upal[63:48]));
p_grpal pg(`GP, .rdat(prd), .datoe(poe), .palout(ppal[15:0]), .palout2(ppal[31:16]), .palout_even(ppal[47:32]), .palout2_odd(ppal[63:48]));
`define SP(V) .addr(ad), .b_rd(rd), .b_wr(wr), .wrdat(wd), .sprno(spr), .hcomp(hcomp), .sclk(sclk), .sys_ce(1'b1), .vclk(rclk), .vid_ce(1'b1), \
	.rstn(rstn), .xpos(V[9:0]), .ypos(V[19:10]), .VR(V[20]), .HR(V[21]), .COLOR(V[25:22]), .PATNO(V[33:26]), .PRI(V[35:34]), \
	.BG0Xpos(V[45:36]), .BG0Ypos(V[55:46]), .BG1Xpos(V[65:56]), .BG1Ypos(V[75:66]), .DISPEN(V[76]), .BG1TXSEL(V[78:77]), .BG0TXSEL(V[80:79]), \
	.BGON(V[82:81]), .HTOTAL(V[90:83]), .HDISP(V[96:91]), .VDISP(V[104:97]), .LH(V[105]), .VRES(V[107:106]), .HRES(V[109:108])
u_sprregs uss(`SP(us), .rddat(usrd), .datoe(usoe));
p_sprregs pss(`SP(ps), .rddat(psrd), .datoe(psoe));

task cmp(input [127:0] u, input [127:0] p, input [8*8-1:0] what);
	begin
		checks = checks + 1;
		if (u !== p) begin diffs = diffs + 1; if (diffs < 8) $display("DIFF %0t %0s: upstream %h, port %h", $time, what, u, p); end
	end
endtask
always @(posedge rclk) begin
	if (n > 20) begin
		cmp(upal, ppal, "palette"); cmp(us, ps, "sprite"); cmp({uoe, usoe}, {poe, psoe}, "oe");
		if (!mid && uoe) begin cmp(urd, prd, "cpu pal"); reads = reads + 1; end
		if (!mid && usoe) begin cmp(usrd, psrd, "cpu spr"); reads = reads + 1; end
	end
	n = n + 1;
	if (n == N) begin
		$display("%0s: x68k_regs, seed %0d, %0d compares, %0d differences, %0d reads, %0d writes", (diffs == 0 && reads > N / 50 && writes > N / 50) ? "PASS" : "FAIL",
			SEED, checks, diffs, reads, writes);
		$finish;
	end
	#1 nh = rnd(0); nl = rnd(0); nh2 = rnd(0); nl2 = rnd(0); spr = rnd(0); hcomp = rnd(0); if (n[9:0] == 0) {gmode, skel} = rnd(0);
end
reg [31:0] r = 0;
integer    c = 0;
always @(posedge sclk) begin
	c = c + 1;
	#1;
	if (c == 20) rstn = 1;
	if (c > 20) case (c % 4)               // an access holds for three clocks; the address is there a clock before a read
		0: begin rd = 0; wr = 0; gcs = 0; r = rnd(0); wd = $random(s);
			ad = r[16] ? {14'h3ac0, r[9:0]} : r[17] ? {16'heb08, 3'd0, r[4:0]} : r[23:0]; ad[0] = 0; end
		1: begin gcs = ~r[16]; if (r[18]) rd = 1; else begin wr = r[20:19]; writes = writes + (wr != 0); end end
		default: ;
	endcase
end
endmodule
