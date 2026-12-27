// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/video_switch.sv with de25/rtl/pll_c128.sv's selector: VDC to VIC-II and back, and a region switch. The sources count
// pixels, so after each change every pixel must come out once, in order, one every 4 clocks of CLK_VIDEO.
`timescale 1ps/1ps
module de25_pll_vid_alt(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
reg c = 0, d = 0; reg [7:0] n = 0;
always #7812 begin c = rst ? 1'b0 : ~c; if (rst) d = 1'b0; else if (c) d = ~d; end
always @(posedge c or posedge rst) if (rst) n <= 0; else if (~&n) n <= n + 1;
assign outclk_0 = c; assign outclk_1 = d; assign locked = &n;
endmodule

// a source of 1 pixel in 2 clocks, 1008 pixels a line, 64 lines (short frames), its colour the number of the pixel
module src(input wire clk, output reg hs = 0, output reg vs = 0, output reg [23:0] rgb = 0);
parameter integer PH = 0;
integer x = PH, y = 0; reg p = 0;
always @(posedge clk) begin
	p <= ~p;
	if (p) begin
		rgb <= rgb + 1'd1;
		if (x == 1007) begin x <= 0; y <= y == 63 ? 0 : y + 1; end else x <= x + 1;
		hs <= x < 60; if (x == 2) vs <= y < 3;
	end
end
endmodule

module c128_video_tb;
parameter integer SWITCHES = 8, SEED = 1, DV = 0, PHV = 0, PHD = 0;
reg clk50 = 0; initial begin #777777; forever #10000 clk50 = ~clk50; end   // no edge before the release
reg c64 = 0, cs = 0, region = 0;
always begin #(region ? 7639 : 7930); c64 = clk50 === 1'bx ? 1'b0 : $time < 900000 ? 1'b0 : ~c64; if (c64) cs = ~cs; end
wire vdc, vdc2x, vlock;
reg refrst = 1; initial #1000 refrst = 0;
pll_vdc pv(.refclk(clk50), .rst(refrst), .clk_50m(clk50), .outclk_0(vdc), .outclk_1(vdc2x), .locked(vlock));
wire h0, v0, h1, v1; wire [23:0] p0, p1;
src #(.PH(PHV)) vic(.clk(cs), .hs(h1), .vs(v1), .rgb(p1));
src #(.PH(PHD)) vd(.clk(vdc), .hs(h0), .vs(v0), .rgb(p0));
reg lock = 0, mode = 0, reset = 1, reset_n = 0;
wire cv, ce, sel, hs, vs, hb, vb; wire [7:0] r, g, b;
video_switch dut(.RESET(reset), .CLK_50M(clk50), .reset_n(reset_n), .c64_pause(1'b0), .ntsc(region), .wide(1'b0), .mode(mode),
	.vdc_position(1'b0), .clk_vic(cs), .vicHsync(h1), .vicVsync(v1), .vicR(p1[23:16]), .vicG(p1[15:8]), .vicB(p1[7:0]),
	.clk_vdc(vdc), .vdcHsync(h0), .vdcVsync(v0), .vdcR(p0[23:16]), .vdcG(p0[15:8]), .vdcB(p0[7:0]),
	.clk_vic2x(c64), .clk_vdc2x(vdc2x), .src_locked(lock & vlock), .clk_video(cv), .ce_pix(ce), .selected(sel),
	.vga_disable(), .hsync(hs), .vsync(vs), .hblank(hb), .vblank(vb), .ilace(), .field1(), .r(r), .g(g), .b(b));
defparam dut.pll_video.mux_vid.DSEL = DV;

integer bad = 0, runt = 0, drops = 0, pixels = 0, sw, seed = SEED, since = 0; reg seen = 0; reg [23:0] last = 0; time e = 0, t0;
always @(cv) begin if (e > 0 && $time - e < 7000) runt = runt + 1; e = $time; end
always @(negedge dut.pll_locked) if ($time > 0) drops = drops + 1;
wire steady = dut.swstate == 0 && dut.pll_locked;
reg [4:0] st = 0;
always @(posedge cv) begin
	since <= ce ? 1 : since + 1;
	st <= steady ? st + {4'd0, ~&st} : 5'd0;
	if (!steady) seen <= 0;
	else if (ce && &st) begin
		seen <= 1; last <= {r, g, b};
		if (seen) begin
			pixels = pixels + 1;
			if (since != 4 || {r, g, b} !== last + 24'd1) begin
				bad = bad + 1; if (bad < 6) $display("BENCH pixel %h after %h, %0d clocks at %0t", {r, g, b}, last, since, $time);
			end
		end
	end
end
initial begin
	#3000000 lock = 1; reset = 0; #2000000 reset_n = 1;
	for (sw = 0; sw < SWITCHES; sw = sw + 1) begin
		wait (dut.swstate == 0 && dut.pll_locked && dut.valid == 2'b11); #($unsigned($random(seed)) % 900000000 + 900000000);   // 0.9 to 1.8 ms of picture
		if (sw % 4 == 3) begin lock = 0; reset_n = 0; #3000000 region = ~region; #3000000 lock = 1; #1000000 reset_n = 1; end
		else begin mode = ~mode; wait (sel == mode); end
		#3000000 t0 = 0; wait (steady); @(posedge cv) t0 = $time; repeat (100) @(posedge cv); t0 = $time - t0;
		if (t0 < (sel ? region ? 1526000 : 1584000 : 1561000) || t0 > (sel ? region ? 1530000 : 1588000 : 1564000)) begin
			bad = bad + 1; $display("BENCH 100 clocks of CLK_VIDEO take %0t with picture %b, region %b", t0, sel, region);
		end
	end
	#9000000;
	if (runt != 0) $display("BENCH %0d short pulses of CLK_VIDEO", runt);
	if (drops < SWITCHES) $display("BENCH the lock fell %0d times in %0d changes", drops, SWITCHES);
	if (bad == 0 && runt == 0 && drops >= SWITCHES && pixels > 100000) $display("PASS: %0d changes, %0d pixels", SWITCHES, pixels);
	else $display("FAIL: bad %0d runt %0d drops %0d pixels %0d", bad, runt, drops, pixels);
	$finish;
end
initial begin #(64'd35000000000 * SWITCHES) $display("FAIL timeout"); $finish; end
endmodule
