// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/dec8_rotate.sh: d8_screen_rotate at this core's picture (256 x 240 at 6 MHz, or HQ2x: 512 x 480) with a DDR port that takes
// +tw ps for a write and stands still for +stall clocks once in each frame, every frame at another place. Each pixel carries its x, y and
// frame: every shown buffer must hold one whole frame, and OVERFLOW must stay low.
`timescale 1ps/1ps
module dec8_rotate_tb;
localparam int HT = 384, VT = 272, FRAMES = 8;
reg clk = 0; always #10417 clk = ~clk;
int FX = 0, TW = 29000, STALL = 0, CCW = 1, LL = 0, wrong = 0, words = 0, shown = 0, most = 0;
int K, WD, HD; always_comb begin K = FX != 0 ? 2 : 1; WD = 256 * K; HD = 240 * K; end
reg reset = 1; int div = 0, h = 0, v = 0, f = 0, vb60 = 0, last = 0; reg vbl = 0;
wire ce = FX != 0 ? div[0] : div == 7;
wire de = h < WD && v < HD, vs = v >= HD + 4 * K && v < HD + 7 * K;
wire [23:0] rgb = {6'(f), 9'(v), 9'(h)};
always @(posedge clk) begin
	div <= (div + 1) % 8; vb60 <= vb60 == 799999 ? 0 : vb60 + 1; vbl <= vb60 < 30000;
	if (ce) begin h <= h + 1; if (h == HT * K - 1) begin h <= 0; v <= v + 1; if (v == VT * K - 1) begin v <= 0; f <= f + 1; end end end
end
task automatic fail(input string w); wrong++; if (wrong < 6) $display("  %s at frame %0d, line %0d, pixel %0d", w, f, v, h); endtask

reg busy = 0; wire we, rd, en, over, rot; wire [28:0] ad; wire [63:0] d; wire [7:0] be, bc; wire [11:0] fw, fh; wire [31:0] fb; wire [13:0] st; wire [4:0] fmt;
d8_screen_rotate dut(.CLK_VIDEO(clk), .reset, .overflow(over), .CE_PIXEL(ce), .VGA_R(rgb[7:0]), .VGA_G(rgb[15:8]), .VGA_B(rgb[23:16]), .VGA_HS(1'b0), .VGA_VS(vs), .VGA_DE(de),
	.rotate_ccw(CCW != 0), .no_rotate(1'b0), .flip(1'b0), .video_rotated(rot), .FB_EN(en), .FB_FORMAT(fmt), .FB_WIDTH(fw), .FB_HEIGHT(fh), .FB_BASE(fb), .FB_STRIDE(st), .FB_VBL(vbl),
	.FB_LL(LL != 0), .DDRAM_CLK(), .DDRAM_BUSY(busy), .DDRAM_BURSTCNT(bc), .DDRAM_ADDR(ad), .DDRAM_DIN(d), .DDRAM_BE(be), .DDRAM_WE(we), .DDRAM_RD(rd));

// the DDR: three buffers of 8 MB, of which 512 x 480 words are used at the most
reg [23:0] mem [0:3][0:(1<<20)-1];
longint free_at = 0; int left = 0, at_line; reg was = 0; reg [100:0] held = 0;
always_comb at_line = ((f * 53 + 7) % 240) * K;
always @(posedge clk) begin
	if (ce && v == at_line && h == 20 * f % WD && STALL != 0) left <= STALL; else if (left != 0) left <= left - 1;
	if (we && !busy) begin
		free_at = ((free_at > $time - 20834) ? free_at : $time) + TW;
		if (be != 8'h0F && be != 8'hF0 || bc != 1 || ad[28:22] != 7'b0010010 || ad[19]) fail("a write outside the buffers");
		mem[ad[21:20]][{ad[18:0], be[4]}] <= be[4] ? d[55:32] : d[23:0]; words <= words + 1;
	end
	busy <= left > 1 || $time + 20834 < free_at;
	if (was && held != {ad, d, be}) fail("a held write changed");
	was <= we && busy; held <= {ad, d, be};
	if (rd) fail("a read");
	if (over) begin if (wrong < 100) fail("overflow"); wrong <= wrong + 100; end
	if (int'(dut.stored) > most) most <= int'(dut.stored);
end
// the screen: at each blanking's end the buffer that is shown for the next 16 ms is read whole
reg vbl_q = 0;
always @(posedge clk) begin
	vbl_q <= vbl;
	if (vbl_q && !vbl && en) begin
		automatic int want = -1, bad = 0; automatic reg [23:0] p;
		if (int'(fw) != HD || int'(fh) != WD || fmt != 5'b00110 || int'(st) < HD * 4) fail("the framebuffer's size");
		for (int y = 0; y < HD; y++) for (int x = 0; x < WD; x++) begin
			p = mem[fb[24:23]][CCW != 0 ? (WD - 1 - x) * (int'(st) / 4) + y : x * (int'(st) / 4) + HD - 1 - y];
			if (want < 0) want = int'(p[23:18]);
			if (p != {6'(want), 9'(y), 9'(x)}) bad++;
		end
		if (bad != 0) fail($sformatf("a shown frame with %0d wrong pixels", bad));
		if (want < last) fail("an older frame shown after a newer one");
		last <= want; shown <= shown + 1;
	end
end
initial begin
	void'($value$plusargs("fx=%d", FX)); void'($value$plusargs("tw=%d", TW)); void'($value$plusargs("stall=%d", STALL)); void'($value$plusargs("ccw=%d", CCW)); void'($value$plusargs("ll=%d", LL));
	repeat (100) @(posedge clk); #1 reset = 0;
	while (f < FRAMES + 3) @(posedge clk);
	$display("%s dec8_rotate: %0d words, %0d frames shown, at most %0d waiting", wrong == 0 && shown >= FRAMES - 3 ? "PASS" : "FAIL", words, shown, most);
	$finish;
end
endmodule
