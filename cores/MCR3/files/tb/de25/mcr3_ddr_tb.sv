// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/mcr3_ddr.sh: rtl/ddram.sv (the turned picture and the music player on one DDR port) with a port that is really busy.
// The picture in the DDR must be the one the DE10's screen_rotate leaves with a port that is never busy; each music word asked for
// must be the file's; a request on the port must stand unchanged until it is taken, and nothing else may be taken.
// +fx 0: 10 MHz, 1: 20 MHz, 2: 40 MHz (HQ2x)  +tw ps a request takes  +stall: 2 us of every 20 without the port  +lat clocks to a word
`timescale 1ns/1ps
module mcr3_ddr_tb;
localparam real PER = 12.5;                                   // CLK_VIDEO, 80 MHz
reg clk = 0; always #(PER / 2) clk = ~clk;
reg ce = 0, hs = 0, vs = 0, de = 0, nor_ = 0, vbl = 0, busy = 0;
reg [23:0] rgb = 0;
wire [28:0] ad0, ad1; wire [63:0] d0, d1; wire [7:0] be0, be1, bc1; wire we0, we1, r1;
reg [24:0] s_addr = 0; reg s_rd = 0; wire s_ack; wire [63:0] s_dout;
reg [63:0] rq = 0; reg rv = 0;
`define V .CLK_VIDEO(clk), .CE_PIXEL(ce), .VGA_R(rgb[7:0]), .VGA_G(rgb[15:8]), .VGA_B(rgb[23:16]), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), \
	.rotate_ccw(1'b0), .no_rotate(nor_), .FB_VBL(vbl), .FB_LL(1'b0)
screen_rotate_de10 u0(`V, .flip(1'b0), .DDRAM_BUSY(1'b0), .DDRAM_ADDR(ad0), .DDRAM_DIN(d0), .DDRAM_BE(be0), .DDRAM_WE(we0));
`DUT u1(`V, .s_addr(s_addr), .s_rd(s_rd), .s_wr(1'b0), .s_dout(s_dout), .s_din(64'd0), .s_be(8'd0), .s_ack(s_ack),
	.DDRAM_BUSY(busy), .DDRAM_BURSTCNT(bc1), .DDRAM_ADDR(ad1), .DDRAM_DIN(d1), .DDRAM_BE(be1), .DDRAM_WE(we1), .DDRAM_RD(r1),
	.DDRAM_DOUT(rq), .DDRAM_DOUT_READY(rv));
integer fx = 0, tw = 0, stall = 0, lat = 40, act = 512, lines = 120, fr = 0, x, y, i;
initial begin
	if ($value$plusargs("fx=%d", fx)) ; if ($value$plusargs("tw=%d", tw)) ; if ($value$plusargs("stall=%d", stall)) ; if ($value$plusargs("lat=%d", lat)) ;
end
function [63:0] word(input [24:0] a); word = {7'h55, a, 32'(a * 32'h9E3779B1) ^ 32'h1234}; endfunction
reg [31:0] m0 [0:(3<<21)-1], m1 [0:(3<<21)-1];
integer wr = 0, took = 0, unlike = 0, moved = 0, away = 0, frames = 0, reads = 0, asked = 0, wrong = 0, both = 0;
reg [110:0] held; reg was = 0; real free_at = 0.0, t_ask = 0, longest = 0;
wire [22:0] k0 = {ad0[21:0], 1'b0}, k1 = {ad1[21:0], 1'b0};
always @(posedge clk) begin
	#1; if (we0) begin wr = wr + 1; if (be0[0]) m0[k0] = d0[31:0]; if (be0[4]) m0[k0 + 1] = d0[63:32]; end
end
// the port
reg [24:0] ra = 0; integer left = 0, w = 0;
always @(posedge clk) begin
	rv <= 0;
	if (left != 0) begin
		if (w != 0) w = w - 1; else begin rv <= 1; rq <= word(ra); ra = ra + 1; left = left - 1; w = $urandom % 4; end end
	if ((we1 === 1'b1 || r1 === 1'b1) && !busy) begin
		took = took + 1;
		if (we1 && r1) both = both + 1;
		if (we1) begin
			if (ad1[28:22] !== 7'b0010010 || k1 >= (3<<21) || (be1 !== 8'h0F && be1 !== 8'hF0 && be1 !== 8'hFF) || bc1 !== 1) away = away + 1;
			if (be1[0]) m1[k1] = d1[31:0]; if (be1[4]) m1[k1 + 1] = d1[63:32]; end
		if (r1) begin
			reads = reads + 1; if (ad1[28:25] !== 4'd3 || left != 0 || bc1 < 1 || bc1 > 2) away = away + 1;
			ra = ad1[24:0]; left = bc1; w = lat; end
		free_at = ((free_at > $realtime - PER) ? free_at : $realtime) + tw / 1000.0;
	end
	if (was && {we1, r1, ad1, bc1, be1, d1} !== held) moved = moved + 1;
	was = (we1 === 1'b1 || r1 === 1'b1) && busy; held = {we1, r1, ad1, bc1, be1, d1};
	busy <= $realtime + PER < free_at || (stall != 0 && ($rtoi($realtime) % 20000) < 2000);
end
// the player, on every second clock: mostly the next word, at times another place
reg slow = 0; always @(posedge clk) slow <= ~slow;
reg out = 0, a0 = 0; integer pause = 50;
always @(posedge clk) if (slow) begin
	a0 <= s_ack;
	if (out) begin
		if (a0 != s_ack) begin
			out <= 0; pause <= 2 + (($urandom % 3 == 0) ? 0 : $urandom % 9000);
			if (s_dout !== word(s_addr)) wrong = wrong + 1;
			if ($realtime - t_ask > longest) longest = $realtime - t_ask; end end
	else if (pause != 0) pause <= pause - 1;
	else if (fr < 9) begin
		s_rd <= ~s_rd; out <= 1; asked = asked + 1; t_ask = $realtime;
		s_addr <= ($urandom % 12 == 0) ? 25'($urandom) : s_addr + 1'd1; end
end
integer t = 0, n = 0;
always @(posedge clk) begin
	t = t + 1; ce <= (fx == 2) ? t[0] : (fx == 1) ? (t[1:0] == 0) : (t[2:0] == 0);
	n = n + 1; vbl <= (n % 1600000) < 40000;
end
task px(input integer c); repeat (c) begin @(posedge clk); while (!ce) @(posedge clk); end endtask
integer k;
task blank(input integer a); begin px(20 * k); hs <= 1; px(40 * k); hs <= 0; px((a - 60) * k); end endtask
initial begin
	for (i = 0; i < (3<<21); i = i + 1) begin m0[i] = 0; m1[i] = 0; end
	#1; k = (fx == 2) ? 2 : 1;
	#200;
	for (fr = 0; fr < 9; fr = fr + 1) begin
		nor_ = fr == 7;
		vs <= 1; repeat (3) blank(634); vs <= 0; repeat (3) blank(634);
		for (y = 0; y < lines; y = y + 1) begin
			for (x = 0; x < act * k; x = x + 1) begin de <= 1; rgb <= $urandom | 24'h010101; px(1); end
			de <= 0; blank(634 - act);
		end
		repeat (lines / 10 - 6) blank(634);
		if (fr == 2) for (i = 0; i < (3<<21); i = i + 1) m1[i] = m0[i];
		if (fr > 2) begin frames = frames + 1; for (i = 0; i < (3<<21); i = i + 1) if (m0[i] !== m1[i]) begin unlike = unlike + 1; m1[i] = m0[i]; end end
	end
	px(4000);
	$display("%s: %0d dots, %0d requests taken, %0d dots unlike after %0d frames; music: %0d words asked, %0d wrong, %0d reads, longest wait %0d us; %0d changed while held, %0d outside, %0d at once%s",
		(unlike == 0 && wrong == 0 && moved == 0 && away == 0 && both == 0 && !out && wr > 50000 && frames == 6 && asked > 100 && reads > 50) ? "PASS" : "FAIL",
		wr, took, unlike, frames, asked, wrong, reads, $rtoi(longest / 1000), moved, away, both, out ? ", the player hangs" : "");
	$finish;
end
endmodule
