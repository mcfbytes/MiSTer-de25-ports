// SPDX-License-Identifier: GPL-3.0-or-later
// The shared screen_rotate with MISTER_DE25 against its DE10 text (screen_rotate_de10, whose port is never busy): the
// same framebuffer settings on every clock and the same writes in the same order, at this core's pixel rates. With TWO the
// reference is rtl/video/screen_rotate_two.sv, whose choice of the three buffers differs: the buffer's number is left out.

// +fx 0: a pixel every 6 clocks, 1: 2x, every 3, 2: HQ2x, four in 6 clocks. +tw ps a write takes. +stall: 2 us of every 20 without the port.
`timescale 1ns/1ps
module setadowntown_rotate_tb;
localparam real PER = 20.8333;                               // 48 MHz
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
screen_rotate      u1(`P(1), .DDRAM_BUSY(busy));

integer fx = 0, tw = 0, stall = 0, act = 384, fr = 0, x, y, i;
initial begin
	if ($value$plusargs("fx=%d", fx)) ; if ($value$plusargs("tw=%d", tw)) ; if ($value$plusargs("stall=%d", stall)) ;
	if ($value$plusargs("act=%d", act)) ;                    // pixels shown of 512 on a line
end
// the writes wanted, and what the port took: a write is lost when a later one comes in its place
reg [100:0] q [0:1048575]; integer wr = 0, rd = 0, lost = 0, bad = 0, fbad = 0, depth = 0, moved = 0;
`ifdef TWO
localparam [100:0] M = ~(101'd3 << 92); localparam [56:0] MF = ~(57'd3 << 48);
`else
localparam [100:0] M = ~101'd0; localparam [56:0] MF = ~57'd0;
`endif
reg [100:0] held; reg was = 0; real free_at = 0.0;
always @(posedge clk) begin
	#1; if (we0) begin q[wr] = {ad0, d0, be0} & M; wr = wr + 1; end
	if (fr > 1 && (f0 & MF) !== (f1 & MF)) fbad = fbad + 1;
end
always @(posedge clk) begin
	if (we1 === 1'b1 && !busy) begin
		i = rd; while (i < wr && q[i] !== ({ad1, d1, be1} & M)) i = i + 1;
		if (i == wr) bad = bad + 1; else begin lost = lost + i - rd; rd = i + 1; end
		free_at = ((free_at > $realtime - PER) ? free_at : $realtime) + tw / 1000.0;
	end
	if (was && {we1, ad1, d1, be1[7:1]} !== held) moved = moved + 1;
	was = we1 === 1'b1 && busy; held = {we1, ad1, d1, be1[7:1]};
	if (fr > 0 && wr - rd > depth) depth = wr - rd;
	busy <= $realtime + PER < free_at || (stall != 0 && ($rtoi($realtime) % 20000) < 2000);
end
// the enables of scandoubler.v for a 6-clock pixel
integer t = 0, n = 0;
always @(posedge clk) begin
	n = (n == 5) ? 0 : n + 1;
	ce <= (fx == 0) ? n == 0 : (fx == 1) ? n == 0 || n == 3 : n != 2 && n != 5;
	t = t + 1; vbl <= (t % 90011) < 4000;
end
task px(input integer c); repeat (c) begin @(posedge clk); while (!ce) @(posedge clk); end endtask
integer k;
initial begin
	#1; k = (fx == 2) ? 2 : 1;                               // pixels sent for one of the machine's
	#200;
	for (fr = 0; fr < 8; fr = fr + 1) begin
		{ccw, nor_, flip, ll} = (fr < 4) ? 4'b0000 : (fr < 5) ? 4'b1000 : (fr < 7) ? 4'b0110 : 4'b0001;
		vs <= 1; px(3 * 512 * k); vs <= 0; px(3 * 512 * k);
		for (y = 0; y < 48; y = y + 1) begin
			for (x = 0; x < act * k; x = x + 1) begin de <= 1; rgb <= $urandom; px(1); end
			de <= 0; px((512 - act) * k);
		end
	end
	px(4000);
	lost = lost + wr - rd;
	verdict;
end
always @(posedge clk) if (bad + moved > 1000) verdict;         // broken: no need to go on
task verdict; begin
	$display("%s: %0d writes, %0d lost, %0d wrong, %0d changed while held, %0d framebuffer mismatches, at most %0d waiting",
		(bad == 0 && fbad == 0 && moved == 0 && lost == 0 && wr > 60000) ? "PASS" : "FAIL", wr, lost, bad, moved, fbad, depth);
	$finish;
end endtask
endmodule
