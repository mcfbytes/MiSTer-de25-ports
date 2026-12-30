// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/steel_rotate.sh: the framework's screen_rotate behind the core's CRT Adjust and arcade_video at this core's rates (45.6 MHz,
// a pixel in 6 clocks, 366 of 500 shown), against a DDR port that takes a write in +tw ps and with +stall is away 2 us in every 20.
// +fx 0: as it is, 2: doubled. +size: -2 to +1, the H-Size of CRT Adjust; 9 leaves CRT Adjust off.
`timescale 1ps/1ps
module steel_rotate_tb;
localparam integer H = 10965;
reg clk = 0; always #H clk = ~clk;
int tw = 72000, stall = 0, fx = 0, size = 9, ccw = 0, frames = 5;
reg rst = 1; reg [2:0] n = 0; reg [8:0] h = 0, v = 240; reg ce = 0, busy = 0, vbl = 0; reg [23:0] rgb = 1;
wire hb = !(h >= 8 && h < 374), vb = v >= 240, hs = !(h >= 392 && h < 428), vs = !(v >= 244 && v < 247);
always @(posedge clk) begin
	n <= (n == 5) ? 3'd0 : n + 3'd1; ce <= n == 5;
	if (ce) begin
		h <= (h == 499) ? 9'd0 : h + 9'd1; if (h == 499) v <= (v == 261) ? 9'd0 : v + 9'd1;
		rgb <= {rgb[22:0], rgb[23] ^ rgb[22] ^ rgb[21] ^ rgb[16]};
	end
end
wire [7:0] cr, cg, cb; wire chs, cvs, chb, cvb, cce, on;
steel_crt crt(.clk(clk), .reset(rst), .ce_in(ce), .enable(size != 9), .hsize_option(size == 1 ? 2'd1 : size == -2 ? 2'd2 : size == -1 ? 2'd3 : 2'd0),
	.hpos_option(5'd0), .vpos_option(5'd0), .r_in(rgb[23:16]), .g_in(rgb[15:8]), .b_in(rgb[7:0]), .hs_in(hs), .vs_in(vs), .hb_in(hb), .vb_in(vb),
	.ce_out(cce), .active(on), .r_out(cr), .g_out(cg), .b_out(cb), .hs_out(chs), .vs_out(cvs), .hb_out(chb), .vb_out(cvb), .read_period());
wire vclk, ace, ahs, avs, ade; wire [7:0] ar, ag, ab; wire [21:0] gb; assign gb[20:0] = 0;
arcade_video #(.WIDTH(366), .DW(24)) video(.clk_video(clk), .ce_pix(on ? cce : ce), .RGB_in(on ? {cr, cg, cb} : rgb), .HBlank(on ? chb : hb), .VBlank(on ? cvb : vb),
	.HSync(on ? chs : hs), .VSync(on ? cvs : vs), .CLK_VIDEO(vclk), .CE_PIXEL(ace), .VGA_R(ar), .VGA_G(ag), .VGA_B(ab), .VGA_HS(ahs), .VGA_VS(avs), .VGA_DE(ade), .VGA_SL(),
	.fx(fx[2:0]), .forced_scandoubler(1'b0), .gamma_bus(gb));
wire fe, we; wire [11:0] fw, fh; wire [28:0] ad; wire [63:0] d; wire [7:0] be;
screen_rotate rotation(.CLK_VIDEO(vclk), .CE_PIXEL(ace), .VGA_R(ar), .VGA_G(ag), .VGA_B(ab), .VGA_HS(ahs), .VGA_VS(avs), .VGA_DE(ade), .rotate_ccw(ccw[0]), .no_rotate(1'b0),
	.flip(1'b0), .video_rotated(), .FB_EN(fe), .FB_FORMAT(), .FB_WIDTH(fw), .FB_HEIGHT(fh), .FB_BASE(), .FB_STRIDE(), .FB_VBL(vbl), .FB_LL(1'b0), .DDRAM_CLK(),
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
	void'($value$plusargs("size=%d", size)); void'($value$plusargs("ccw=%d", ccw));
	repeat (20) @(posedge clk); rst <= 0;
	while (fr < 5) @(posedge clk);
	made <= 0; taken <= 0; repeat (20000) @(posedge clk);            // the queue of the last frame has run dry
	while (fr < 5 + frames) @(posedge clk);
	repeat (20000) @(posedge clk);
	px = 366 * 240 * ((fx != 0) ? 2 : 1) * frames;
	$display("%s: %0d pixels made (%0d wanted), %0d written, lost %0d, turned %0dx%0d, %0d changed while held, at most %0d waiting",
		(made == px && taken == made && !rotation.wq_lost && moved == 0 && fe) ? "PASS" : "FAIL", made, px, taken, made - taken, fw, fh, moved, most);
	$finish;
end
endmodule
