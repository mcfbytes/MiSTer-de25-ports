// SPDX-License-Identifier: GPL-3.0-or-later
// The video card (cga.v and all below it), both texts on one bus and one picture memory: every output equal on every
// clock, through CGA and Tandy modes, OSD offsets, random palette writes and both scan doubler settings.
`timescale 1ns/1ps
module tandy_video_tb;
	logic clk = 1'b0;
	always #17.46 clk = ~clk;
	int n = 40, bad = 0, compared = 0, vs = 0, hs = 0, lit = 0, dbl = 0;

	logic [14:0] bus_a = 15'd0;
	logic ior = 1'b1, iow = 1'b1, aen = 1'b1;
	logic [7:0] bus_d = 8'd0, ram_d = 8'd0;
	logic splash = 1'b0, thin = 1'b0, tandy = 1'b1, sd = 1'b0;
	logic [3:0] hoff = 4'd0;
	logic [2:0] voff = 3'd0, vsw = 3'd0, hsw = 3'd0;

`define PORTS(S) .clk(clk), .bus_a(bus_a), .bus_ior_l(ior), .bus_iow_l(iow), .bus_memr_l(1'b0), .bus_memw_l(1'b0), .bus_d(bus_d), \
	.bus_aen(aen), .bus_rdy(), .ram_d(ram_d), .comp_video(), .splashscreen(splash), .thin_font(thin), .tandy_video(tandy), \
	.scandouble_en(sd), .cga_hw(1'b1), .crt_h_offset(hoff), .crt_v_offset(voff), .vsync_width_osd(vsw), \
	.hsync_width_osd(hsw), .clkdiv(o``S[4:0]), .bus_out(o``S[12:5]), .bus_dir(o``S[13]), .ram_we_l(o``S[14]), .ram_a(o``S[33:15]), \
	.hsync(o``S[34]), .hblank(o``S[35]), .dbl_hsync(o``S[36]), .vsync(o``S[37]), .vblank(o``S[38]), .vblank_border(o``S[39]), \
	.std_hsyncwidth(o``S[40]), .de_o(o``S[41]), .video(o``S[45:42]), .dbl_video(o``S[49:46]), .grph_mode(o``S[50]), \
	.hres_mode(o``S[51]), .tandy_color_16(o``S[52])
	wire [52:0] o0, o1;
	cga_de10 #(.BLINK_MAX(24'd200000)) r (`PORTS(0));
	cga_de25 #(.BLINK_MAX(24'd200000)) d (`PORTS(1));

	// any fixed pattern will do, with block characters (B0 to DF) among the codes
	always @(posedge clk) if (o0[14]) ram_d <= 8'(({13'd0, o0[33:15]} * 32'h9E3779B1) >> 23);

	logic h0 = 1'b0, v0 = 1'b0;
	always @(negedge clk) begin
		compared++;
		if (o0 !== o1) begin bad++; if (bad < 10) $display("differs at %0t: %h, upstream %h", $realtime, o1, o0); end
		if (o0[37] & ~v0) vs++;
		if (o0[34] & ~h0) hs++;
		if (o0[45:42] != 4'd0) lit++;
		if (sd && o0[49:46] != 4'd0) dbl++;
		v0 = o0[37]; h0 = o0[34];
	end

	task automatic out(input logic [14:0] a, input logic [7:0] v);
		@(negedge clk) bus_a = a; bus_d = v; aen = 1'b0;
		repeat (3) @(negedge clk);
		iow = 1'b0; repeat (12) @(negedge clk);
		iow = 1'b1; repeat (3) @(negedge clk);
		aen = 1'b1;
	endtask
	task automatic inp(input logic [14:0] a);
		@(negedge clk) bus_a = a; aen = 1'b0;
		repeat (3) @(negedge clk);
		ior = 1'b0; repeat (12) @(negedge clk);
		ior = 1'b1; @(negedge clk) aen = 1'b1;
	endtask
	task automatic crtc(input logic [7:0] i, input logic [7:0] v); out(15'h3D4, i); out(15'h3D5, v); endtask
	// Tandy's array: the index at 3DA, the value at 3DE
	task automatic gate(input logic [7:0] i, input logic [7:0] v); out(15'h3DA, i); out(15'h3DE, v); endtask
	task automatic table_(input logic [7:0] t [0:9]); for (int i = 0; i < 10; i++) crtc(8'(i), t[i]); endtask
	// small frames (64 lines or so) at real line lengths, so that many modes and settings pass in one run
	logic [7:0] text80 [0:9] = '{8'd113, 8'd80, 8'd90, 8'd10, 8'd8, 8'd2, 8'd5, 8'd6, 8'd2, 8'd7};
	logic [7:0] text40 [0:9] = '{8'd56,  8'd40, 8'd44, 8'd6,  8'd8, 8'd2, 8'd5, 8'd6, 8'd2, 8'd7};
	logic [7:0] graph2 [0:9] = '{8'd56,  8'd40, 8'd44, 8'd6,  8'd34, 8'd2, 8'd20, 8'd28, 8'd2, 8'd1};
	logic [7:0] graph4 [0:9] = '{8'd113, 8'd80, 8'd90, 8'd10, 8'd17, 8'd2, 8'd10, 8'd13, 8'd2, 8'd3};

	initial begin
		void'($value$plusargs("n=%d", n));
		for (int i = 0; i < n; i++) begin
			case (i % 7)          // the mode port, Tandy's mode register and the CRTC
			0: begin out(15'h3D8, 8'h29); gate(8'h03, 8'h00); table_(text80); end                          // text, 80 columns
			1: begin out(15'h3D8, 8'h28); gate(8'h03, 8'h00); table_(text40); crtc(8'd9, 8'd15); end       // text, 40, tall rows
			2: begin out(15'h3D8, 8'h2A); gate(8'h03, 8'h00); table_(graph2); end                          // 320x200, 4 colours
			3: begin out(15'h3D8, 8'h1A); gate(8'h03, 8'h00); table_(graph2); end                          // 640x200, 2
			4: begin out(15'h3D8, 8'h0A); gate(8'h03, 8'h10); table_(graph2); end                          // 160x200, 16
			5: begin out(15'h3D8, 8'h0B); gate(8'h03, 8'h10); table_(graph4); end                          // 320x200, 16
			6: begin out(15'h3D8, 8'h1B); gate(8'h03, 8'h08); table_(graph4); end                          // 640x200, 4
			endcase
			for (int p = 0; p < 16; p++) gate(8'(16 + p), 8'(i < 7 ? p : ($urandom & 15)));
			out(15'h3D9, 8'(i < 7 ? 8'h30 : $urandom)); gate(8'h02, 8'($urandom)); tandy = (i % 9) != 8;
			crtc(8'd10, 8'd6); crtc(8'd11, 8'd7); crtc(8'd14, 8'd0); crtc(8'd15, 8'($urandom & 127));
			sd = i[0] ^ i[3]; hoff = 4'(i); voff = 3'(i >> 1); hsw = 3'(i < 14 ? 0 : $urandom); vsw = 3'(i < 14 ? 0 : $urandom);
			thin = (i % 11) == 10;
			// four frames, with register reads and single palette writes in the middle of lines
			repeat (40) begin
				repeat (12000 + ($urandom & 1023)) @(negedge clk);
				if ($urandom & 1) inp(15'h3DA); else inp(15'h3D5);
				if (($urandom & 3) == 0) gate(8'(16 + ($urandom & 15)), 8'($urandom));
			end
		end
		$display("%0d modes, %0d clocks compared, %0d lines, %0d frames, %0d and %0d lit pixels, %0d mismatches", n, compared, hs, vs, lit, dbl, bad);
		if (bad == 0 && vs > n && hs > 100 * n && lit > compared / 20 && dbl > compared / 40) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule
