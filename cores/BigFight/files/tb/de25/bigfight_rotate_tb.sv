// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/bigfight_rotate.sh: rtl/bigfight_screen_rotate.sv behind arcade_video at this core's rates (50 MHz, a pixel in 8 clocks, 320 of 400
// and 240 of 261 shown), against a DDR port that takes a write in +tw ps and with +stall is away 2 us in every 20. +fx 0: as it is, 1: HQ2x, 2: doubled.
// u: the build's, with the longer queue. n: the DE25 form with the DE10's queue, against o, the DE10 text: alike on every clock.
`timescale 1ps/1ps
module bigfight_rotate_tb;
localparam integer H = 10000;
reg clk = 0; always #H clk = ~clk;
int tw = 42000, stall = 0, fx = 0, ccw = 0, flip = 0, frames = 4;
reg rst = 1; reg [2:0] n = 0; reg [8:0] h = 0, v = 240; reg ce = 0, busy = 0, vbl = 0; reg [23:0] rgb = 1;
wire hb = h >= 320, vb = v >= 240, hs = h >= 336 && h < 376, vs = v >= 242 && v < 249;
always @(posedge clk) begin
	n <= n + 3'd1; ce <= n == 7;
	if (ce) begin
		h <= (h == 399) ? 9'd0 : h + 9'd1; if (h == 399) v <= (v == 260) ? 9'd0 : v + 9'd1;
		rgb <= {rgb[22:0], rgb[23] ^ rgb[22] ^ rgb[21] ^ rgb[16]};
	end
end
wire vclk, ace, ahs, avs, ade; wire [7:0] ar, ag, ab; wire [21:0] gb; assign gb[20:0] = 0;
arcade_video #(.WIDTH(320), .DW(24)) video(.clk_video(clk), .ce_pix(ce), .RGB_in(rgb), .HBlank(hb), .VBlank(vb), .HSync(hs), .VSync(vs),
	.CLK_VIDEO(vclk), .CE_PIXEL(ace), .VGA_R(ar), .VGA_G(ag), .VGA_B(ab), .VGA_HS(ahs), .VGA_VS(avs), .VGA_DE(ade), .VGA_SL(),
	.fx(fx[2:0]), .forced_scandoubler(1'b0), .gamma_bus(gb));
`define NETS(o) wire o``rot, o``en, o``we, o``rd; wire [4:0] o``fmt; wire [11:0] o``w, o``h; wire [31:0] o``base; wire [13:0] o``str; wire [28:0] o``ad; \
	wire [63:0] o``d; wire [7:0] o``be; wire [169:0] o``all = {o``rot, o``en, o``we, o``rd, o``fmt, o``w, o``h, o``base, o``str, o``ad, o``d[63:32] ^ o``d[31:0], o``d[23:0], o``be};
`define P(o) .CLK_VIDEO(vclk), .reset(rst), .CE_PIXEL(ace), .VGA_R(ar), .VGA_G(ag), .VGA_B(ab), .VGA_HS(ahs), .VGA_VS(avs), .VGA_DE(ade), \
	.rotate_ccw(ccw[0]), .no_rotate(flip[0]), .flip(flip[0]), .video_rotated(o``rot), .FB_EN(o``en), .FB_FORMAT(o``fmt), .FB_WIDTH(o``w), .FB_HEIGHT(o``h), \
	.FB_BASE(o``base), .FB_STRIDE(o``str), .FB_VBL(vbl), .FB_LL(1'b0), .DDRAM_CLK(), .DDRAM_BUSY(busy), .DDRAM_BURSTCNT(), \
	.DDRAM_ADDR(o``ad), .DDRAM_DIN(o``d), .DDRAM_BE(o``be), .DDRAM_WE(o``we), .DDRAM_RD(o``rd)
`NETS(u_)
`NETS(n_)
`NETS(o_)
bigfight_screen_rotate #(.FIFO_BITS(10)) rotate(`P(u_));
bigfight_screen_rotate      dn(`P(n_));
bigfight_screen_rotate_de10 od(`P(o_));
longint free_at = 0; int made = 0, taken = 0, moved = 0, most = 0, fr = 0, bad = 0, diffs = 0; reg was = 0, vsq = 0, judge = 0; reg [100:0] held = 0;
always @(posedge clk) begin
	if (rotate.push) made <= made + 1;
	if (u_we && !busy) begin taken <= taken + 1; free_at = ((free_at > $time - 2*H) ? free_at : $time) + tw; end
	if (was && {u_we, u_ad, u_d, u_be[6:0]} != held) moved <= moved + 1;
	was <= u_we && busy; held <= {u_we, u_ad, u_d, u_be[6:0]};
	if (judge && rotate.bad) bad <= bad + 1;
	if (judge && n_all != o_all) diffs <= diffs + 1;
	if (int'(rotate.count) > most) most <= int'(rotate.count);
	busy <= $time + 2*H < free_at || (stall != 0 && ($time % 20000000) < 2000000);
	vbl <= ($time % 16666667) < 600000;
	vsq <= avs; if (avs && !vsq) fr <= fr + 1;
end
initial begin int px;
	void'($value$plusargs("tw=%d", tw)); void'($value$plusargs("stall=%d", stall)); void'($value$plusargs("fx=%d", fx));
	void'($value$plusargs("flip=%d", flip)); void'($value$plusargs("ccw=%d", ccw));
	repeat (20) @(posedge clk); rst <= 0;
	while (fr < 5) @(posedge clk);
	repeat (20000) @(posedge clk); made <= 0; taken <= 0; judge <= 1;       // in vertical blanking, the queue has run dry
	while (fr < 5 + frames) @(posedge clk);
	repeat (20000) @(posedge clk);
	px = 320 * 240 * ((fx == 1) ? 4 : (fx != 0) ? 2 : 1) * frames;
	$display("%s: %0d pixels made (%0d wanted), %0d written, lost %0d, %0d clocks of a bad frame, turned %0dx%0d, %0d changed while held, %0d clocks unlike the DE10 text, at most %0d waiting",
		(made == px && taken == made && bad == 0 && diffs == 0 && moved == 0 && u_en) ? "PASS" : "FAIL", made, px, taken, made - taken, bad, u_w, u_h, moved, diffs, most);
	$finish;
end
endmodule
