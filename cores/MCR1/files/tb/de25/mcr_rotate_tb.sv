// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/mcr_rotate_a5.sv against the DE10 text of the framework's screen_rotate (screen_rotate_de10, whose port is never
// busy): the same framebuffer settings on every clock, and the same bytes in the DDR when a frame is done.
// +fx 0: 10 MHz, a dot every 8 clocks (15 kHz), 1: 20 MHz, every 4 (scandoubler or "Hi-Res"), 2: 40 MHz, every 2 (HQ2x).
// +tw ps a write takes. +stall: 2 us of every 20 without the port. +lines of a frame, with a tenth more for the blank.
`timescale 1ns/1ps
module mcr_rotate_tb;
localparam real PER = 12.5;                                   // CLK_VIDEO, 80 MHz
reg clk = 0; always #(PER / 2) clk = ~clk;
reg ce = 0, vs = 0, de = 0, ccw = 0, nor_ = 0, flip = 0, vbl = 0, ll = 0, busy = 0;
reg [23:0] rgb = 0;
wire [56:0] f0, f1; wire [28:0] ad0, ad1; wire [63:0] d0, d1; wire [7:0] be0, be1, bc0, bc1; wire we0, we1, r0, r1, c0, c1, v0, v1;
wire [31:0] b0, b1;
assign f0[56:44] = b0[31:19], f1[56:44] = b1[31:19];
`define P(n) .CLK_VIDEO(clk), .CE_PIXEL(ce), .VGA_R(rgb[7:0]), .VGA_G(rgb[15:8]), .VGA_B(rgb[23:16]), .VGA_HS(1'b0), .VGA_VS(vs), \
	.VGA_DE(de), .rotate_ccw(ccw), .no_rotate(nor_), .flip(flip), .video_rotated(v``n), .FB_EN(f``n[0]), .FB_FORMAT(f``n[5:1]), \
	.FB_WIDTH(f``n[17:6]), .FB_HEIGHT(f``n[29:18]), .FB_BASE(b``n), .FB_STRIDE(f``n[43:30]), .FB_VBL(vbl), .FB_LL(ll), \
	.DDRAM_CLK(c``n), .DDRAM_BURSTCNT(bc``n), .DDRAM_ADDR(ad``n), .DDRAM_DIN(d``n), .DDRAM_BE(be``n), .DDRAM_WE(we``n), .DDRAM_RD(r``n)
screen_rotate_de10 u0(`P(0), .DDRAM_BUSY(1'b0));
`DUT               u1(`P(1), .DDRAM_BUSY(busy));

integer fx = 0, tw = 0, stall = 0, act = 512, lines = 120, fr = 0, x, y, i;
initial begin
	if ($value$plusargs("fx=%d", fx)) ; if ($value$plusargs("tw=%d", tw)) ; if ($value$plusargs("stall=%d", stall)) ;
	if ($value$plusargs("act=%d", act)) ; if ($value$plusargs("lines=%d", lines)) ;
end
// both DDRs: three buffers of 8 MB, a dot a word
reg [31:0] m0 [0:(3<<21)-1], m1 [0:(3<<21)-1];
integer wr = 0, took = 0, unlike = 0, fbad = 0, moved = 0, away = 0, frames = 0;
reg [101:0] held; reg was = 0; real free_at = 0.0;
wire [22:0] k0 = {ad0[21:0], 1'b0}, k1 = {ad1[21:0], 1'b0};
always @(posedge clk) begin
	#1; if (we0) begin
		wr = wr + 1; if (ad0[28:22] !== 7'b0010010 || k0 >= (3<<21)) away = away + 1;
		if (be0[0]) m0[k0] = d0[31:0]; if (be0[4]) m0[k0 + 1] = d0[63:32];
	end
	if (fr > 1 && {f0, v0, bc0, r0} !== {f1, v1, bc1, r1}) fbad = fbad + 1;
end
always @(posedge clk) begin
	if (we1 === 1'b1 && !busy) begin
		took = took + 1; if (ad1[28:22] !== 7'b0010010 || k1 >= (3<<21) || (be1 !== 8'h0F && be1 !== 8'hF0 && be1 !== 8'hFF)) away = away + 1;
		if (be1[0]) m1[k1] = d1[31:0]; if (be1[4]) m1[k1 + 1] = d1[63:32];
		free_at = ((free_at > $realtime - PER) ? free_at : $realtime) + tw / 1000.0;
	end
	if (was && {we1, ad1, d1, be1} !== held) moved = moved + 1;
	was = we1 === 1'b1 && busy; held = {we1, ad1, d1, be1};
	busy <= $realtime + PER < free_at || (stall != 0 && ($rtoi($realtime) % 20000) < 2000);
end
integer t = 0, n = 0;
always @(posedge clk) begin
	n = (n == 7) ? 0 : n + 1;
	ce <= (fx == 0) ? n == 0 : (fx == 1) ? n[1:0] == 0 : n[0] == 0;
	t = t + 1; vbl <= (t % 90011) < 4000;
end
task px(input integer c); repeat (c) begin @(posedge clk); while (!ce) @(posedge clk); end endtask
integer k;
initial begin
	for (i = 0; i < (3<<21); i = i + 1) begin m0[i] = 0; m1[i] = 0; end
	#1; k = (fx == 2) ? 2 : 1;                               // dots sent for one of the machine's
	#200;
	for (fr = 0; fr < 9; fr = fr + 1) begin
		{ccw, nor_, flip, ll} = (fr < 4) ? 4'b0000 : (fr < 6) ? 4'b1000 : (fr < 8) ? 4'b0110 : 4'b0001;
		vs <= 1; px(3 * 634 * k); vs <= 0; px(3 * 634 * k);
		for (y = 0; y < lines; y = y + 1) begin
			for (x = 0; x < act * k; x = x + 1) begin de <= 1; rgb <= $urandom | 24'h010101; px(1); end
			de <= 0; px((634 - act) * k);
		end
		px((lines / 10 - 6) * 634 * k);                       // the rest of the blank; the last words must be out before the next frame
		// the framebuffer's first frame starts without an address, on the DE10 too: it is not compared
		if (fr == 2) for (i = 0; i < (3<<21); i = i + 1) m1[i] = m0[i];
		if (fr > 2) begin frames = frames + 1; for (i = 0; i < (3<<21); i = i + 1) if (m0[i] !== m1[i]) begin unlike = unlike + 1; m1[i] = m0[i]; end end
	end
	$display("%s: %0d dots, %0d writes, %0d dots unlike after %0d frames, %0d changed while held, %0d outside, %0d framebuffer mismatches",
		(unlike == 0 && fbad == 0 && moved == 0 && away == 0 && wr > 50000 && frames == 6) ? "PASS" : "FAIL", wr, took, unlike, frames, moved, away, fbad);
	$finish;
end
endmodule
