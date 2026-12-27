// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/video_side_by_side.sv's VDC panel on a slow DDR. First half: a read now and then waits 2400 clocks (38 us, over the
// DE10's deadline of 1792), and every pixel must still be right. Second half: some wait 9000, and a line that comes too
// late must be black, never another line's.
`timescale 1ps/1ps
module rgbicolor(input wire [3:0] palette, input wire [3:0] rgbi, output wire [7:0] r, output wire [7:0] g, output wire [7:0] b);
assign r = {palette, rgbi}; assign g = {4'd0, rgbi}; assign b = 8'd0;
endmodule

module c128_sbs_tb;
parameter integer SEED = 1, VW = 320, VH = 24, HALF = 14;   // the VDC's picture; VIC frames in each half
reg cv = 0, cs = 0; always begin #7930; cv = ~cv; if (cv) cs = ~cs; end
reg cd = 0; initial begin #1234; forever #15625 cd = ~cd; end
integer bad = 0, sm = SEED, shown = 0, black = 0, late = 0, slow = 0, slower = 0, frames = 0;
reg reset = 1, check = 0, second = 0; initial #3000000 reset = 0;
function [3:0] f(input integer x, input integer y); f = 4'(x ^ (x >> 4) ^ (y * 3) ^ (y >> 4)); endfunction

// the VIC: 2016 clk_sys a line, 64 lines (short frames)
integer vx = 0, vy = 0; reg hs = 0, vs = 0;
always @(posedge cs) begin
	if (vx == 2015) begin vx <= 0; vy <= vy == 63 ? 0 : vy + 1; end else vx <= vx + 1;
	hs <= vx < 120; if (vx == 4) vs <= vy < 3;
	if (vx == 0 && vy == 0) frames = frames + 1;
end
// the VDC: one pixel in two clocks
integer dx = 0, dy = 0; reg ce = 0, ah = 0, av = 0; reg [3:0] px = 0;
always @(posedge cd) begin
	ce <= ~ce;
	if (ce) begin
		if (dx == VW + 39) begin dx <= 0; dy <= dy == VH + 4 ? 0 : dy + 1; end else dx <= dx + 1;
		ah <= dx < VW; av <= dy < VH; px <= f(dx, dy);
	end
end

wire [7:0] bl, be; wire [28:0] ad; wire [63:0] wd; wire rd, we;
reg busy = 0, rdy = 0; reg [63:0] q = 0;
video_side_by_side dut(.reset(reset), .clk_vic(cs), .clk_video(cv), .clk_vdc(cd), .vic_hs(hs), .vic_vs(vs), .vic_rgb(24'd0),
	.vdc_ce(ce), .vdc_h(ah), .vdc_v(av), .vdc_pixel(px), .palette(4'd0), .ce(), .hs(), .vs(), .hb(), .vb(), .rgb(), .height(),
	.ddr_clk(), .ddr_busy(busy), .ddr_burst(bl), .ddr_addr(ad), .ddr_din(wd), .ddr_be(be), .ddr_rd(rd), .ddr_we(we),
	.ddr_dout(q), .ddr_ready(rdy));

// the memory
reg [63:0] mem [0:65535]; integer i, owed = 0, lag = 0, k; reg [15:0] ra = 0;
initial for (i = 0; i < 65536; i = i + 1) mem[i] = 64'd0;
always @(posedge cv) begin
	rdy <= 0;
	if (we && !busy) mem[ad[15:0]] <= wd;
	if (rd && !busy) begin
		if (bl != 64) begin bad = bad + 1; $display("BENCH burst %0d", bl); end
		owed = bl; ra = ad[15:0]; lag = 20 + $unsigned($random(sm)) % 80; k = $unsigned($random(sm)) % 16;
		if (k == 0) begin lag = 2400; slow = slow + 1; end
		if (k == 1 && second) begin lag = 9000; slower = slower + 1; end
	end
	else if (lag > 0) lag = lag - 1;
	else if (owed > 0) begin rdy <= 1; q <= mem[ra]; ra = ra + 16'd1; owed = owed - 1; end
	busy <= owed != 0 || $unsigned($random(sm)) % 4 == 0;
end

// what the panel must show, one clock after each output pixel
reg cmp = 0, on = 0; reg [3:0] want = 0; integer sx, sy;
always @(posedge cv) begin
	if (cmp && check) begin
		if (dut.use_vdc && !on) begin bad = bad + 1; if (bad < 8) $display("BENCH the panel is on outside its place at %0t", $time); end
		if (on && dut.use_vdc) begin
			shown = shown + 1;
			if (dut.color !== want) begin bad = bad + 1; if (bad < 8) $display("BENCH line %0d: %h, wanted %h at %0t", dut.line_y, dut.color, want, $time); end
		end
		if (on && !dut.use_vdc) begin if (second) late = late + 1; else begin black = black + 1; if (black < 4) $display("BENCH line %0d is black at %0t", dut.line_y, $time); end end
	end
	cmp <= dut.ticks[0];
	if (dut.ticks[0]) begin
		sx = dut.vdc_x; sy = dut.line_y; sy = sy - dut.top;
		on <= dut.screen_x >= 768 && dut.screen_x < 1536 && sx < dut.view_width && sy >= 0 && sy < dut.view_height && !dut.line_blank;
		want <= f(VW > 768 ? sx * 2 : sx, VH > dut.height ? sy * 2 : sy);
	end
end
initial begin
	wait (frames == 8);  wait (dut.line_blank); check = 1;   // the frame buffer and the geometry are there
	wait (frames == 8 + HALF); second = 1;
	wait (frames == 8 + 2 * HALF);
	if (bad == 0 && black == 0 && shown > 100000 && slow > 10 && slower > 10 && late > 0)
		$display("PASS: %0d pixels, %0d slow reads, %0d slower ones, %0d black pixels after them", shown, slow, slower, late);
	else $display("FAIL: bad %0d black %0d shown %0d slow %0d slower %0d late %0d", bad, black, shown, slow, slower, late);
	$finish;
end
initial begin #(64'd8000000000 * (8 + 2 * HALF)) $display("FAIL timeout"); $finish; end
endmodule
