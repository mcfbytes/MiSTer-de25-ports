// SPDX-License-Identifier: GPL-3.0-or-later
// PCjr.sv's border blanking (HBlank_fixed) behind the real video card, both texts. The DE10's block runs on ce_pixel_cga
// itself, 2 ns after the 28.6 MHz edge, as a clock taken from a register does. Compared on every clock.
`timescale 1ns/1ps
module pcjr_border_tb;
	logic clk = 1'b0;
	always #17.46 clk = ~clk;
	logic [14:0] bus_a = 15'd0;
	logic ior = 1'b1, iow = 1'b1, aen = 1'b1;
	logic [7:0] bus_d = 8'd0;
	logic [3:0] hoff = 4'd0;
	logic [2:0] hsw = 3'd0;
	int bad = 0, compared = 0, edges = 0, together = 0, lines = 0;

`define PORTS(S) .clk(clk), .bus_a(bus_a), .bus_ior_l(ior), .bus_iow_l(iow), .bus_memr_l(1'b0), .bus_memw_l(1'b0), .bus_d(bus_d), \
	.bus_aen(aen), .ram_d(8'd0), .splashscreen(1'b0), .thin_font(1'b0), .tandy_video(1'b1), .scandouble_en(1'b0), \
	.pcjr_addr_mode(2'd0), .cga_hw(1'b1), .crt_h_offset(hoff), .crt_v_offset(3'd0), .vsync_width_osd(3'd0), \
	.hsync_width_osd(hsw), .hsync(hs``S), .std_hsyncwidth(std``S)
	wire hs0, hs1, hs1_next, std0, std1, ce0, ce1, hb0, hb1;
	cga_de10 #(.BLINK_MAX(24'd200000)) r (`PORTS(0));
	cga_de25 #(.BLINK_MAX(24'd200000)) d (`PORTS(1), .hsync_next(hs1_next));
	border_de10 br (.clk_28_636(clk), .HSync(hs0), .HSync_next(1'b0), .std_hsyncwidth(std0), .ce_pixel_cga(ce0), .HBlank_fixed(hb0));
	border_de25 bd (.clk_28_636(clk), .HSync(hs1), .HSync_next(hs1_next), .std_hsyncwidth(std1), .ce_pixel_cga(ce1), .HBlank_fixed(hb1));

	logic h0 = 1'b0, c0 = 1'b0, b0 = 1'b1;
	always @(negedge clk) begin
		compared++;
		if ({hb0, ce0, hs0} !== {hb1, ce1, hs1}) begin
			bad++; if (bad < 10) $display("differs at %0t: %b, upstream %b", $realtime, {hb1, ce1, hs1}, {hb0, ce0, hs0});
		end
		if (hs0 & ~h0) begin lines++; if (ce0 & ~c0) together++; end
		if (hb0 != b0) edges++;
		h0 = hs0; c0 = ce0; b0 = hb0;
	end

	task automatic out(input logic [14:0] a, input logic [7:0] v);
		@(negedge clk) bus_a = a; bus_d = v; aen = 1'b0;
		repeat (3) @(negedge clk);
		iow = 1'b0; repeat (12) @(negedge clk);
		iow = 1'b1; repeat (3) @(negedge clk);
		aen = 1'b1;
	endtask
	task automatic crtc(input logic [7:0] i, input logic [7:0] v); out(15'h3D4, i); out(15'h3D5, v); endtask
	task automatic gate(input logic [7:0] i, input logic [7:0] v);
		@(negedge clk) bus_a = 15'h3DA; aen = 1'b0; ior = 1'b0; repeat (12) @(negedge clk);
		ior = 1'b1; @(negedge clk) aen = 1'b1;
		out(15'h3DA, i); out(15'h3DA, v);
	endtask

	initial begin
		for (int i = 0; i < 64; i++) begin        // 80 and 40 columns, every sync width of the menu, every offset
			gate(8'h00, i[0] ? 8'h08 : 8'h09);
			crtc(8'd0, i[0] ? 8'd56 : 8'd113); crtc(8'd1, i[0] ? 8'd40 : 8'd80); crtc(8'd2, i[0] ? 8'd44 : 8'd90);
			crtc(8'd3, i[4] ? 8'd6 : 8'd10);
			hsw = 3'(i >> 1); hoff = 4'(i * 5);
			repeat (1824 * 12) @(negedge clk);
		end
		$display("%0d clocks compared, %0d lines, %0d of them on ce_pixel_cga's own edge, %0d blanking edges, %0d mismatches",
			compared, lines, together, edges, bad);
		if (bad == 0 && lines > 600 && together > 300 && together < lines && edges > 1000) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule
