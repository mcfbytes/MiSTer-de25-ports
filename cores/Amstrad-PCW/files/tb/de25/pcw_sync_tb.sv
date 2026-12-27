// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/video_sync.sv as the DE25 build reads it: every "CRT H-Sync Adjust" and "CRT V-Sync Adjust" from -8 to 7, PAL and NTSC.
// The sync pulses keep their length, move by the adjustment, and the line and the frame keep theirs (tb/de25/pcw_sync.sh).
`timescale 1ns/1ps
module pcw_sync_tb;
reg clk = 0; always #5 clk = ~clk;
reg rst = 1, ntsc = 0; reg [3:0] hs = 0, vs = 0;
wire o_hs, o_vs, o_hb, o_vb;
video_sync dut(.i_clk(clk), .i_pix_stb(1'b1), .i_rst(rst), .i_ntsc(ntsc), .i_prefetch(4'd0), .VShift(vs), .HShift(hs),
	.o_hs(o_hs), .o_vs(o_vs), .o_hblank(o_hb), .o_vblank(o_vb), .o_flyback(), .o_active(), .o_fetch_active(), .o_fetch_x(),
	.o_screenstart(), .o_linestart(), .o_mode_latch(), .o_animate(), .o_x(), .o_y(), .o_timer());
integer bad = 0, n = 0, i, h, v, hl, hp, vl, vp, act, lines, wl, wp;
task check(input string s, input integer got, input integer want);
	n = n + 1; if (got != want) begin bad = bad + 1; if (bad < 9) $display("BENCH ntsc %0d H %0d V %0d %s: %0d, wanted %0d", ntsc, h, v, s, got, want); end
endtask
initial begin
	for (i = 0; i < 2; i = i + 1) for (h = -8; h < 8; h = h + 1) for (v = -8; v < 8; v = v + 1) begin
		ntsc = 1'(i); hs = 4'(h); vs = 4'(v); rst = 1; repeat (3) @(negedge clk); rst = 0;
		lines = i != 0 ? 260 : 312; hl = 0; hp = -1; vl = 0; vp = -1; act = 0;
		for (wl = 0; wl < lines; wl = wl + 1) for (wp = 0; wp < 1024; wp = wp + 1) begin   // one whole frame, pixel by pixel
			if (wl == 5) begin if (!o_hs) begin hl = hl + 1; if (hp < 0) hp = wp; end if (!o_hb) act = act + 1; end
			if (wp == 0 && !o_vs) begin vl = vl + 1; if (vp < 0) vp = wl; end
			@(negedge clk);
		end
		check("sync length", hl, 64); check("sync start", hp, 76 - h); check("pixels", act, 720);
		check("vertical sync length", vl, 4); check("vertical sync start", vp, i != 0 ? 230 - v : 276 - v);
		check("the frame's end", 32'(dut.v_count) * 2048 + 32'(dut.h_count), 0);
	end
	if (bad == 0 && n == 3072) $display("PASS pcw_sync: %0d checks", n); else $display("FAIL pcw_sync: %0d of %0d checks", bad, n);
	$finish;
end
endmodule
