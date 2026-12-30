// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/thunderjaws_rotate.sh: the core's picture path (thunderjaws_video_output) with the turned picture on, against a DDR
// port that takes one write in +tw ps, and with +stall is away for 2 us of every 20. +fx 0: 1x, 1: HQ2x, 2: doubled.
`timescale 1ps/1ps
module thunderjaws_rotate_tb;
localparam integer H = 11640;
reg clk = 0; always #H clk = ~clk;
int tw = 42000, stall = 0, fx = 0, ccw = 0, frames = 6;
reg rst = 1; reg [2:0] n = 0; reg [8:0] h = 0, v = 240; reg ce = 0; reg vbl = 0, busy = 0;
wire de = h < 336 && v < 240, hs = h >= 350 && h < 390, vs = v >= 242 && v < 245;
reg [23:0] rgb = 0; wire [21:0] gb; assign gb[20:0] = 0;
wire we, rd; wire [28:0] ad; wire [63:0] d; wire [7:0] be, bc; wire fe, ovf; wire [4:0] ff; wire [11:0] fw, fh; wire [31:0] fb; wire [13:0] fs;
thunderjaws_video_output dut(.clk_sys(clk), .init_reset(rst), .raw_ce(ce), .raw_de(de), .raw_hs(hs), .raw_vs(vs), .raw_h(h), .raw_v(v), .raw_rgb(rgb),
	.crt_enable(1'b0), .crt_size(5'd0), .crt_vertical(5'd0), .crt_horizontal(7'd0), .direct_video(1'b0), .forced_scandoubler(1'b0), .effect(fx[2:0]),
	.aspect_choice(2'd0), .scale_mode(2'd0), .rotate90(1'b1), .rotate_ccw(ccw[0]), .hdmi_width(12'd1920), .hdmi_height(12'd1080), .gamma_bus(gb),
	.ce_pixel(), .vga_de(), .vga_hs(), .vga_vs(), .vga_rgb(), .vga_sl(), .video_arx(), .video_ary(), .fb_vblank(vbl), .ddram_busy(busy),
	.fb_enable(fe), .fb_format(ff), .fb_width(fw), .fb_height(fh), .fb_base(fb), .fb_stride(fs), .ddram_clk(), .ddram_we(we), .ddram_rd(rd),
	.ddram_address(ad), .ddram_data(d), .ddram_byteenable(be), .ddram_burstcount(bc), .rotation_overflow(ovf));
always @(posedge clk) begin
	n <= (n == 5) ? 3'd0 : n + 3'd1; ce <= n == 5;
	if (ce) begin
		h <= (h == 455) ? 9'd0 : h + 9'd1; if (h == 455) v <= (v == 261) ? 9'd0 : v + 9'd1;
		rgb <= {rgb[22:0], rgb[23] ^ rgb[22] ^ rgb[21] ^ rgb[16]} | 24'd1;
	end
end
// the port: it takes a write when BUSY is low; the queue behind it holds none
longint free_at = 0; longint writes = 0, moved = 0, most = 0; reg was = 0; reg [100:0] held = 0;
always @(posedge clk) begin
	if (we && !busy) begin writes <= writes + 1; free_at = ((free_at > $time - 2*H) ? free_at : $time) + tw; end
	if (was && {we, ad, d, be[6:0]} != held) moved <= moved + 1;
	was <= we && busy; held <= {we, ad, d, be[6:0]};
	if (longint'(dut.rotation.count) > most) most <= longint'(dut.rotation.count);
	busy <= $time + 2*H < free_at || (stall != 0 && ($time % 20000000) < 2000000);
	vbl <= ($time % 16666667) < 600000;
end
initial begin int good, lost;
	void'($value$plusargs("tw=%d", tw)); void'($value$plusargs("stall=%d", stall)); void'($value$plusargs("fx=%d", fx)); void'($value$plusargs("ccw=%d", ccw));
	repeat (20) @(posedge clk); rst <= 0;
	while (dut.rotation.completed_frames + dut.rotation.dropped_frames < 2) @(posedge clk);   // the size is learned in the first two
	good = dut.rotation.completed_frames; lost = dut.rotation.dropped_frames;
	while (dut.rotation.completed_frames + dut.rotation.dropped_frames < good + lost + frames) @(posedge clk);
	good = dut.rotation.completed_frames - good; lost = dut.rotation.dropped_frames - lost;
	$display("%s: %0d frames whole, %0d dropped, overflow %0d, %0dx%0d, %0d writes, %0d changed while held, at most %0d waiting",
		(lost == 0 && good == frames && !ovf && moved == 0 && fe && !rd && bc == 1) ? "PASS" : "FAIL", good, lost, ovf, fw, fh, writes, moved, most);
	$finish;
end
endmodule
