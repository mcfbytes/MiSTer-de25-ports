// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/tumble_rotate.sh: the framework's screen_rotate behind arcade_video and the core's own pixel enables (48 MHz, a pixel in 7 clocks, 321 of 442 shown, 241 of 274 lines), against a DDR port that takes a write in +tw ps and with +stall is away 2 us in every 20.
// +fx: the scandoubler's setting (1: HQ2x). +raster: 0 58 Hz, 1 60 Hz, 2 7 MHz. +ccw, +flip: 90 the other way, 180.
`timescale 1ps/1ps
module tumble_rotate_tb;
localparam integer H = 10416;
reg clk = 0; always #H clk = ~clk;
int tw = 72000, stall = 0, fx = 0, raster = 0, ccw = 0, flip = 0, frames = 4;
reg [8:0] h = 0, v = 250; reg busy = 0, vbl = 0; reg [23:0] rgb = 1; reg hb = 1, vb = 1, hs = 0, vs = 0; wire ce;
tumble_pxlcen cen(.clk(clk), .raster(raster[1:0]), .LHBL(~hb), .LVBL(~vb), .pxl_cen(ce), .pxl2_cen());
always @(posedge clk) if (ce) begin                                  // the raster of tumble_game.sv's jtframe_vtimer
	h <= (h == 441) ? 9'd0 : h + 9'd1; if (h == 341) v <= (v == 273) ? 9'd0 : v + 9'd1;
	if (h == 320) begin hb <= 1; if (v == 248) vb <= 1; if (v == 7) vb <= 0; end else if (h == 441) hb <= 0;
	if (h == 341) begin hs <= 1; if (v == 250) vs <= 1; if (v == 253) vs <= 0; end else if (h == 368) hs <= 0;
	rgb <= {rgb[22:0], rgb[23] ^ rgb[22] ^ rgb[21] ^ rgb[16]};
end
wire vclk, ace, ahs, avs, ade; wire [7:0] ar, ag, ab; wire [21:0] gb; assign gb[20:0] = 0;
arcade_video #(.WIDTH(320), .DW(24)) video(.clk_video(clk), .ce_pix(ce), .RGB_in(rgb), .HBlank(hb), .VBlank(vb),
	.HSync(hs), .VSync(vs), .CLK_VIDEO(vclk), .CE_PIXEL(ace), .VGA_R(ar), .VGA_G(ag), .VGA_B(ab), .VGA_HS(ahs), .VGA_VS(avs), .VGA_DE(ade), .VGA_SL(),
	.fx(fx[2:0]), .forced_scandoubler(1'b0), .gamma_bus(gb));
wire fe, we; wire [11:0] fw, fh; wire [28:0] ad; wire [63:0] d; wire [7:0] be;
screen_rotate rotation(.CLK_VIDEO(vclk), .CE_PIXEL(ace), .VGA_R(ar), .VGA_G(ag), .VGA_B(ab), .VGA_HS(ahs), .VGA_VS(avs), .VGA_DE(ade), .rotate_ccw(ccw[0]), .no_rotate(flip[0]),
	.flip(flip[0]), .video_rotated(), .FB_EN(fe), .FB_FORMAT(), .FB_WIDTH(fw), .FB_HEIGHT(fh), .FB_BASE(), .FB_STRIDE(), .FB_VBL(vbl), .FB_LL(1'b0), .DDRAM_CLK(),
	.DDRAM_BUSY(busy), .DDRAM_BURSTCNT(), .DDRAM_ADDR(ad), .DDRAM_DIN(d), .DDRAM_BE(be), .DDRAM_WE(we), .DDRAM_RD());
longint free_at = 0; int made = 0, taken = 0, moved = 0, most = 0, fr = 0; reg was = 0, vsq = 0; reg [93:0] held = 0;
always @(posedge clk) begin
	if (rotation.ram_wr) made <= made + 1;
	if (we && !busy) begin taken <= taken + 1; free_at = ((free_at > $time - 2*H) ? free_at : $time) + tw; end
	if (was && {we, ad, d} != held) moved <= moved + 1;
	was <= we && busy; held <= {we, ad, d};
	if (int'(10'(rotation.wq_wp - rotation.wq_rp)) > most) most <= int'(10'(rotation.wq_wp - rotation.wq_rp));
	busy <= $time + 2*H < free_at || (stall != 0 && ($time % 20000000) < 2000000);
	vbl <= ($time % 16666667) < 600000;
	vsq <= avs; if (avs && !vsq) fr <= fr + 1;
end
initial begin int px;
	void'($value$plusargs("tw=%d", tw)); void'($value$plusargs("stall=%d", stall)); void'($value$plusargs("fx=%d", fx));
	void'($value$plusargs("raster=%d", raster)); void'($value$plusargs("ccw=%d", ccw)); void'($value$plusargs("flip=%d", flip));
		while (fr < 5) @(posedge clk);
	made <= 0; taken <= 0; repeat (20000) @(posedge clk);            // the queue of the last frame has run dry
	while (fr < 5 + frames) @(posedge clk);
	repeat (20000) @(posedge clk);
	// the scandoubler shows a few pixels more at the picture's corner, and with HQ2x at 60 Hz one line
	px = 321 * 241 * ((fx == 1) ? 4 : (fx != 0) ? 2 : 1) * frames;
	$display("%s: %0d pixels made (%0d wanted), %0d written, lost %0d, picture %0dx%0d, %0d changed while held, at most %0d waiting",
		(made >= px && made <= px + (fx == 0 ? 0 : px / 100) && taken == made && !rotation.wq_lost && moved == 0 && fe) ? "PASS" : "FAIL", made, px, taken, made - taken, fw, fh, moved, most);
	$finish;
end
endmodule
