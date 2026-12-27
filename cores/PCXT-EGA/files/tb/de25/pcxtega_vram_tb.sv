// SPDX-License-Identifier: GPL-3.0-or-later
// The EGA/VGA card on this board's memories against upstream's text, clock for clock (run by tb/de25/pcxtega_vram.sh,
// which makes `card_ref` and every `*_ref` module from the upstream commit). `card` is Peripherals.sv's own wiring.
`timescale 1ps/1ps

module card (
	input  wire        clk_video, clock, clk_ram, reset,
	input  wire [14:0] bus_a,
	input  wire  [7:0] bus_d,
	input  wire        bus_iow_l, bus_ior_l, mem_evt, native_osd,
	input  wire  [1:0] profile,
	output wire  [7:0] bus_out,
	input  wire [15:0] cpu_addr,
	input  wire  [7:0] cpu_din,
	input  wire        cpu_read, cpu_write, fb_active, fb_read_n, fb_write_n,
	output wire  [7:0] plane_dout, fb_dout,
	output wire        plane_ready, fb_ready,
	output wire  [5:0] r, g, b,
	output wire        hs, vs, hb, vb, de, dot, pix, active13, private_planes, shown
);

wire [15:0] EGA_FETCH_ADDR;
wire EGA_FETCH_AHEAD_EN;
wire EGA_FETCH_DATA_VALID;
wire EGA_FETCH_EN;
wire [7:0] EGA_PLANE0_DOUT;
wire [7:0] EGA_PLANE1_DOUT;
wire [7:0] EGA_PLANE2_DOUT;
wire [7:0] EGA_PLANE3_DOUT;
wire [7:0] EGA_TEXT_ATTR;
wire [15:0] EGA_TEXT_CELL_ADDR;
wire [7:0] EGA_TEXT_CHAR;
wire EGA_TEXT_DATA_VALID;
wire EGA_TEXT_FETCH_EN;
wire [15:0] EGA_TEXT_FONT_ADDR;
wire [7:0] EGA_TEXT_GLYPH;
wire [15:0] VGA_FRAMEBUFFER_ADDR;
wire VGA_FRAMEBUFFER_AHEAD_EN;
wire VGA_FRAMEBUFFER_DATA_VALID;
wire [7:0] VGA_FRAMEBUFFER_PIXEL;
wire VGA_FRAMEBUFFER_READ_EN;
wire [7:0] ega_bit_mask_cfg;
wire ega_cfg_toggle;
wire ega_chain2_read_cfg;
wire ega_chain2_write_cfg;
wire [7:0] ega_color_compare_cfg;
wire [7:0] ega_color_dont_care_cfg;
wire ega_cpu_access_slot_cfg;
wire [3:0] ega_enable_set_reset_cfg;
wire ega_extended_memory_cfg;
wire [1:0] ega_mem_map_sel_cfg;
wire ega_odd_even_mode_cfg;
wire ega_page_select_cfg;
wire [3:0] ega_plane_write_mask_cfg;
wire [1:0] ega_read_mode_cfg;
wire [1:0] ega_read_plane_sel_cfg;
wire [1:0] ega_rop_select_cfg;
wire [2:0] ega_rotate_count_cfg;
wire [7:0] ega_set_reset_cfg;
wire [1:0] ega_write_mode_cfg;

ega_top ega1 
    (
        .clk                        (clk_video),
        .reset                      (reset),
        .bus_a                      (bus_a),
        .bus_ior_l                  (bus_ior_l),
        .bus_iow_l                  (bus_iow_l),
        .bus_d                      (bus_d),
        .bus_out                    (bus_out),
        .bus_dir                    (),
        .bus_aen                    (1'b0),
        .ega_fetch_addr             (EGA_FETCH_ADDR),
        .ega_fetch_en               (EGA_FETCH_EN),
`ifndef CARD_REF
        .ega_fetch_ahead_en         (EGA_FETCH_AHEAD_EN),
`endif
        .ega_plane0_data            (EGA_PLANE0_DOUT),
        .ega_plane1_data            (EGA_PLANE1_DOUT),
        .ega_plane2_data            (EGA_PLANE2_DOUT),
        .ega_plane3_data            (EGA_PLANE3_DOUT),
        .ega_fetch_data_valid       (EGA_FETCH_DATA_VALID),
        .ega_text_cell_addr         (EGA_TEXT_CELL_ADDR),
        .ega_text_font_addr         (EGA_TEXT_FONT_ADDR),
        .ega_text_fetch_en          (EGA_TEXT_FETCH_EN),
        .ega_text_char              (EGA_TEXT_CHAR),
        .ega_text_attr              (EGA_TEXT_ATTR),
        .ega_text_glyph             (EGA_TEXT_GLYPH),
        .ega_text_data_valid        (EGA_TEXT_DATA_VALID),
        .vga_framebuffer_addr      (VGA_FRAMEBUFFER_ADDR),
        .vga_framebuffer_read_en   (VGA_FRAMEBUFFER_READ_EN),
`ifndef CARD_REF
        .vga_framebuffer_ahead_en  (VGA_FRAMEBUFFER_AHEAD_EN),
`endif
        .vga_framebuffer_pixel     (VGA_FRAMEBUFFER_PIXEL),
        .vga_framebuffer_data_valid(VGA_FRAMEBUFFER_DATA_VALID),
        .cpu_mem_select             (mem_evt),
        .cpu_mem_write              (mem_evt),
        .ega_cfg_toggle             (ega_cfg_toggle),
        .ega_plane_write_mask_out   (ega_plane_write_mask_cfg),
        .ega_odd_even_mode_out      (ega_odd_even_mode_cfg),
        .ega_cpu_access_slot_out    (ega_cpu_access_slot_cfg),
        .ega_chain2_write_out       (ega_chain2_write_cfg),
        .ega_chain2_read_out        (ega_chain2_read_cfg),
        .ega_extended_memory_out    (ega_extended_memory_cfg),
        .ega_mem_map_sel_out        (ega_mem_map_sel_cfg),
        .ega_page_select_out        (ega_page_select_cfg),
        .ega_write_mode_out         (ega_write_mode_cfg),
        .ega_read_mode_out          (ega_read_mode_cfg),
        .ega_read_plane_sel_out     (ega_read_plane_sel_cfg),
        .ega_color_compare_out      (ega_color_compare_cfg),
        .ega_color_dont_care_out    (ega_color_dont_care_cfg),
        .ega_bit_mask_out           (ega_bit_mask_cfg),
        .ega_set_reset_out          (ega_set_reset_cfg),
        .ega_enable_set_reset_out   (ega_enable_set_reset_cfg),
        .ega_rop_select_out         (ega_rop_select_cfg),
        .ega_rotate_count_out       (ega_rotate_count_cfg),
        .ega_blink_counter_out      (),
        .ega_blink_state_out        (),
        .hsync                      (hs),
        .dbl_hsync                  (),
        .hblank                     (hb),
        .vsync                      (vs),
        .vblank                     (vb),
        .vblank_border              (),
        .std_hsyncwidth             (),
        .de_o                       (de),
        .ega_red                    (r),
        .ega_green                  (g),
        .ega_blue                   (b),
        .ega_display_sel_out        (shown),
        .ega_dot_toggle_out         (dot),
        .ega_dot_clock_sel_out      (),
        .ega_scandouble_active_out  (),
        .ega_vmode_toggle_out       (),
        .ega_mode350_out            (),
        .ega_active_dots_out        (),
        .ega_active_lines_out       (),
        .splashscreen               (1'b0),
        .thin_font                  (1'b0),
        .scandouble_en              (1'b0),
        .ega_enabled                (1'b1),
        .ega_monitor_profile        (profile),
        .vga_enabled               (1'b1),
        .vga_mode13_native         (native_osd),
        .vga_mode13_set            (1'b0),
        .vga_mode13_clear          (1'b0),
        .vga_mode13_active_out     (active13),
        .vga_unchained256_active_out(),
        .vga_mode13_wide_clock_out (),
        .vga_planar_memory_active_out(private_planes),
        .vga_mode13_pixel_toggle_out(pix),
        .crt_h_offset               (4'd0),
        .crt_v_offset               (3'd0),
        .vsync_width_osd            (3'd0),
        .hsync_width_osd            (3'd0)
    );
ega_vram_bram_frontend ega_vram_frontend
    (
        .clock                      (clock),
        .reset_cpu                  (reset),
        .reset_video                (reset),
        .clk_video                  (clk_video),
        .cpu_addr                   (cpu_addr),
        .cpu_a16                    (1'b0),
        .cpu_din                    (cpu_din),
        .cpu_read                   (cpu_read),
        .cpu_write                  (cpu_write),
        .cpu_dout                   (plane_dout),
        .cpu_ready                  (plane_ready),
        .video_addr                 (EGA_FETCH_ADDR),
        .video_read_en              (EGA_FETCH_EN),
`ifndef CARD_REF
        .clk_ram                    (clk_ram),
        .video_private              (private_planes),
        .video_ahead_en             (EGA_FETCH_AHEAD_EN),
`endif
        .video_plane0               (EGA_PLANE0_DOUT),
        .video_plane1               (EGA_PLANE1_DOUT),
        .video_plane2               (EGA_PLANE2_DOUT),
        .video_plane3               (EGA_PLANE3_DOUT),
        .video_data_valid           (EGA_FETCH_DATA_VALID),
        .text_cell_addr             (EGA_TEXT_CELL_ADDR),
        .text_font_addr             (EGA_TEXT_FONT_ADDR),
        .text_fetch_en              (EGA_TEXT_FETCH_EN & shown),
        .text_char                  (EGA_TEXT_CHAR),
        .text_attr                  (EGA_TEXT_ATTR),
        .text_glyph                 (EGA_TEXT_GLYPH),
        .text_data_valid            (EGA_TEXT_DATA_VALID),
        .cfg_toggle                 (ega_cfg_toggle),
        .plane_write_mask           (ega_plane_write_mask_cfg),
        .odd_even_mode              (ega_odd_even_mode_cfg),
        .cpu_access_en              (ega_cpu_access_slot_cfg),
        .chain2_write               (ega_chain2_write_cfg),
        .chain2_read                (ega_chain2_read_cfg),
        .extended_memory            (ega_extended_memory_cfg),
        .mem_map_sel                (ega_mem_map_sel_cfg),
        .page_select                (ega_page_select_cfg),
        .write_mode                 (ega_write_mode_cfg),
        .read_mode                  (ega_read_mode_cfg),
        .read_plane_sel             (ega_read_plane_sel_cfg),
        .color_compare              (ega_color_compare_cfg),
        .color_dont_care            (ega_color_dont_care_cfg),
        .bit_mask                   (ega_bit_mask_cfg),
        .set_reset                  (ega_set_reset_cfg),
        .enable_set_reset           (ega_enable_set_reset_cfg),
        .rop_select                 (ega_rop_select_cfg),
        .rotate_count               (ega_rotate_count_cfg)
    );
vga_a000_cpu_frontend vga_a000_cpu_frontend_inst
    (
        .clock                      (clock),
        .reset                      (reset),
        .clk_video                  (clk_video),
        .active                     (fb_active),
        .address                    ({4'hA, cpu_addr}),
        .cpu_din                    (cpu_din),
        .iorq                       (1'b0),
        .address_enable_n           (1'b0),
        .memory_read_n              (fb_read_n),
        .memory_write_n             (fb_write_n),
        .a000_select                (),
        .cpu_cycle                  (),
        .cpu_dout                   (fb_dout),
        .cpu_ready                  (fb_ready),
        .video_addr                 (VGA_FRAMEBUFFER_ADDR),
        .video_read_en              (VGA_FRAMEBUFFER_READ_EN),
`ifndef CARD_REF
        .clk_ram                    (clk_ram),
        .video_ahead_en             (VGA_FRAMEBUFFER_AHEAD_EN),
`endif
        .video_pixel                (VGA_FRAMEBUFFER_PIXEL),
        .video_data_valid           (VGA_FRAMEBUFFER_DATA_VALID)
    );

endmodule

module pcxtega_vram_tb;
parameter real TV = 34920.6;     // clk_video, ps: 34920.6 (28.636 MHz) or 39682.5 (25.2 MHz)
parameter real PH = 1234.0;      // its first edge, ps
parameter NATIVE = 0;            // the OSD's native VGA rate
parameter FRAMES = 2;            // pictures compared per mode
parameter SWITCH = 0;            // 1: clk_video changes between the two rates while every mode runs, as mm_clkmux does it
parameter EARLY = 0;             // a planted fault, which must fail: the crossing keeps the RAM's output one clk_ram too early

reg clk_ram = 0, clock = 0, clk = 0;
initial forever begin
	#5000 begin clk_ram = 1; clock = 1; end
	#5000 clk_ram = 0;
	#5000 begin clk_ram = 1; clock = 0; end
	#5000 clk_ram = 0;
end
// a change of rate leaves the clock low for up to 80 ns more and never cuts a pulse short
real    tv = TV;
integer switches = 0;
initial begin #(PH) ; forever begin
	clk = 1; #(tv / 2.0); clk = 0; #(tv / 2.0);
	if (SWITCH != 0 && $urandom % 20000 == 0) begin tv = tv > 37000.0 ? 34920.6 : 39682.5; switches = switches + 1; #($urandom % 80000); end
end end

reg         reset = 1;
reg  [14:0] bus_a = 0;
reg   [7:0] bus_d = 0;
reg         bus_iow_l = 1, bus_ior_l = 1, mem_evt = 0;
reg   [1:0] profile = 0;
reg  [15:0] cpu_addr = 0;
reg   [7:0] cpu_din = 0;
reg         cpu_read = 0, cpu_write = 0, fb_active = 0, fb_read_n = 1, fb_write_n = 1;

wire  [7:0] bo, bo_r, pd, pd_r, fd, fd_r;
wire        prdy, prdy_r, frdy, frdy_r;
wire [28:0] v, v_r;              // everything the raster sends out
wire        a13, a13_r, shown, shown_r, priv, priv_r;
assign v[28:26] = {a13, priv, shown};
assign v_r[28:26] = {a13_r, priv_r, shown_r};
card dut (.clk_video(clk), .clock, .clk_ram, .reset, .bus_a, .bus_d, .bus_iow_l, .bus_ior_l, .mem_evt,
	.native_osd(NATIVE != 0), .profile, .bus_out(bo), .cpu_addr, .cpu_din, .cpu_read, .cpu_write, .fb_active, .fb_read_n, .fb_write_n,
	.plane_dout(pd), .fb_dout(fd), .plane_ready(prdy), .fb_ready(frdy),
	.r(v[5:0]), .g(v[11:6]), .b(v[17:12]), .hs(v[18]), .vs(v[19]), .hb(v[20]), .vb(v[21]), .de(v[22]), .dot(v[23]), .pix(v[24]),
	.active13(a13), .private_planes(priv), .shown(shown));
card_ref ref_ (.clk_video(clk), .clock, .clk_ram, .reset, .bus_a, .bus_d, .bus_iow_l, .bus_ior_l, .mem_evt,
	.native_osd(NATIVE != 0), .profile, .bus_out(bo_r), .cpu_addr, .cpu_din, .cpu_read, .cpu_write, .fb_active, .fb_read_n, .fb_write_n,
	.plane_dout(pd_r), .fb_dout(fd_r), .plane_ready(prdy_r), .fb_ready(frdy_r),
	.r(v_r[5:0]), .g(v_r[11:6]), .b(v_r[17:12]), .hs(v_r[18]), .vs(v_r[19]), .hb(v_r[20]), .vb(v_r[21]), .de(v_r[22]), .dot(v_r[23]), .pix(v_r[24]),
	.active13(a13_r), .private_planes(priv_r), .shown(shown_r));
assign v[25] = 1'b0;
assign v_r[25] = 1'b0;

// ---- compare: the raster before each video edge, the CPU's side before each chipset edge
integer bad = 0, bad_cpu = 0, compared = 0, lit = 0, quiet = 0, colours = 0;
reg     check = 0;
reg [17:0] last_rgb = 0;
always @(posedge clk) begin
	// a register write reaches a private raster's address two clocks later than upstream's (de25/NOTES.md)
	if (!bus_iow_l || reset) quiet <= 16; else if (quiet != 0) quiet <= quiet - 1;
	if (check && quiet == 0 && bus_iow_l) begin
		compared <= compared + 1;
		if (v[17:0] != 0) lit <= lit + 1;
		if (v[17:0] != last_rgb) colours <= colours + 1;
		last_rgb <= v[17:0];
		if (v !== v_r) begin
			bad <= bad + 1;
			if (bad < 5) $display("FAIL raster at %0t: %h, upstream %h", $realtime, v, v_r);
		end
	end
end
always @(posedge clock) if (!reset) begin
	if (prdy !== prdy_r || frdy !== frdy_r || (prdy && cpu_read && pd !== pd_r) || (frdy && !fb_read_n && fd !== fd_r)) begin
		bad_cpu <= bad_cpu + 1;
		if (bad_cpu < 5) $display("FAIL CPU at %0t: %b%b %h %h, upstream %b%b %h %h", $realtime, prdy, frdy, pd, fd, prdy_r, frdy_r, pd_r, fd_r);
	end
end

// ---- upstream's register helpers and mode tables, cut from rtl/video/TESTBENCH/ega_raster_baseline_tb.v by the script
integer i, m;
`include "modes.vh"

function [7:0] h8(input integer x);
	reg [31:0] h;
	begin h = x * 32'h9E3779B1; h = h ^ (h >> 15); h = h * 32'h85EBCA77; h8 = h[27:20]; end
endfunction
task fill;
	integer a;
	begin
		for (a = 0; a < 65536; a = a + 1) begin
			dut.ega_vram_frontend.u_ega_vram.plane0_ram.mem[a] = h8(a);          ref_.ega_vram_frontend.u_ega_vram.plane0[a] = h8(a);
			dut.ega_vram_frontend.u_ega_vram.plane1_ram.mem[a] = h8(a + 65536);  ref_.ega_vram_frontend.u_ega_vram.plane1[a] = h8(a + 65536);
			dut.ega_vram_frontend.u_ega_vram.plane2_ram.mem[a] = h8(a + 131072); ref_.ega_vram_frontend.u_ega_vram.plane2[a] = h8(a + 131072);
			dut.ega_vram_frontend.u_ega_vram.plane3_ram.mem[a] = h8(a + 196608); ref_.ega_vram_frontend.u_ega_vram.plane3[a] = h8(a + 196608);
			dut.vga_a000_cpu_frontend_inst.framebuffer.ram.mem[a] = h8(a + 262144); ref_.vga_a000_cpu_frontend_inst.framebuffer.mem[a] = h8(a + 262144);
		end
	end
endtask
// one CPU cycle to the planes, or to the packed framebuffer
task cpu(input fb, input wr, input [15:0] a, input [7:0] d);
	begin
		@(negedge clock); cpu_addr = a; cpu_din = d;
		if (fb) begin fb_active = 1; if (wr) fb_write_n = 0; else fb_read_n = 0; end
		else if (wr) cpu_write = 1; else cpu_read = 1;
		repeat (2) @(negedge clock);
		while (!(fb ? frdy_r : prdy_r)) @(negedge clock);
		repeat ($urandom % 3) @(negedge clock);
		cpu_read = 0; cpu_write = 0; fb_read_n = 1; fb_write_n = 1;
		repeat (1 + $urandom % 4) @(negedge clock);
	end
endtask
// random CPU traffic for FRAMES pictures. Writes stay in the top 1 KB, which no mode here shows: a byte written
// while the raster reads it has no defined value on either board
task watch(input [8*20-1:0] name, input fb);
	integer f, c0, l0, k0;
	begin
		repeat (3) @(posedge v_r[19]);
		c0 = compared; l0 = lit; k0 = colours; check = 1; f = 0;
		fork
			begin repeat (FRAMES) @(posedge v_r[19]); f = 1; end
			while (!f) begin
				if ($urandom % 3 == 0) cpu(fb, 1'b1, 16'hFC00 | ($urandom & 16'h03FF), $urandom);
				else cpu(fb, 1'b0, $urandom, 8'h00);
			end
		join
		check = 0;
		$display("%0s: %0d video clocks, %0d lit, %0d colour changes, shown %b private %b", name, compared - c0, lit - l0, colours - k0, shown_r, priv_r);
		if (lit - l0 < 1000 || colours - k0 < 1000) begin bad = bad + 1; $display("FAIL %0s: there is no picture to compare", name); end
	end
endtask

// the CPU's port under random register settings (write modes, latches, masks, chain, colour compare), each byte written soon
// read back; the raster is not looked at
integer storm_wr = 0, storm_rd = 0;
reg [15:0] sa;
task storm(input fb, input integer rounds);
	integer j, k;
	begin
		for (j = 0; j < rounds; j = j + 1) begin
			if (!fb) begin
				seq_write(8'h02, $urandom); seq_write(8'h04, $urandom & 8'h0E);
				for (k = 0; k < 9; k = k + 1) if (k != 6 && $urandom % 2) gfx_write(k, $urandom);
				repeat (8) @(posedge clk);
			end
			sa = $urandom;
			for (k = 0; k < 60; k = k + 1) begin
				if ($urandom % 2) begin cpu(fb, 1'b1, sa ^ ($urandom & 16'h0007), $urandom); storm_wr = storm_wr + 1; end
				else begin cpu(fb, 1'b0, sa ^ ($urandom & 16'h0007), 8'h00); storm_rd = storm_rd + 1; end
			end
		end
	end
endtask

initial begin
	fill();
	if (EARLY) force dut.ega_vram_frontend.u_ega_vram.crt_cross.q_v = dut.ega_vram_frontend.u_ega_vram.crt_cross.a_v;
	repeat (40) @(posedge clk); reset = 0; repeat (40) @(posedge clk);
	load_tables();
	for (m = 0; m < MODES; m = m + 1) begin
		program_mode(m); profile = prof[m];
		watch("EGA mode", 1'b0);
		crtc_write(8'h0C, 8'h12); crtc_write(8'h0D, 8'h37); crtc_write(8'h08, 8'h03);      // start address, preset row
		attr_write(8'h13, 8'h05);                                                          // pan
		watch("EGA mode, scrolled", 1'b0);
		attr_write(8'h13, 8'h00); crtc_write(8'h0C, 8'h00); crtc_write(8'h0D, 8'h00); crtc_write(8'h08, 8'h00);
	end
	io_write(15'h03C8, 8'h00);                                                             // a DAC palette
	for (i = 0; i < 768; i = i + 1) io_write(15'h03C9, h8(i + 999) >> 2);
	io_write(15'h03CD, 8'h13);
	watch("mode 13h", 1'b1);
	crtc_write(8'h0C, 8'h15); crtc_write(8'h0D, 8'h53); crtc_write(8'h18, 8'h40); attr_write(8'h13, 8'h06);
	watch("mode 13h, scrolled", 1'b1);
	crtc_write(8'h0C, 8'h00); crtc_write(8'h0D, 8'h00); crtc_write(8'h18, 8'hFF); attr_write(8'h13, 8'h00);
	seq_write(8'h04, 8'h06); gfx_write(8'h05, 8'h40); gfx_write(8'h06, 8'h05);             // unchained
	crtc_write(8'h01, 8'h4F);
	watch("unchained 256", 1'b0);
	crtc_write(8'h0C, 8'h20); crtc_write(8'h0D, 8'h11);
	watch("unchained, scrolled", 1'b0);
	// line compare 320 (bit 8 is in register 07h): the lower screen from address 0, panned with it and without
	crtc_write(8'h18, 8'h40); crtc_write(8'h13, 8'h2B); attr_write(8'h13, 8'h06); attr_write(8'h10, 8'h08);
	watch("unchained, split", 1'b0);
	crtc_write(8'h09, 8'h01); crtc_write(8'h18, 8'h83); attr_write(8'h13, 8'h02); attr_write(8'h10, 8'h28);
	watch("unchained, split 2", 1'b0);
	io_write(15'h03CD, 8'h0D);
	crtc_write(8'h13, 8'h14); crtc_write(8'h18, 8'hFF); attr_write(8'h13, 8'h00);
	watch("planar 16", 1'b0);
	crtc_write(8'h18, 8'h40); crtc_write(8'h13, 8'h16); attr_write(8'h13, 8'h05); attr_write(8'h10, 8'h08);
	watch("planar 16, split", 1'b0);
	crtc_write(8'h18, 8'h83); crtc_write(8'h0C, 8'h20); attr_write(8'h13, 8'h03); attr_write(8'h10, 8'h28);
	watch("planar 16, split 2", 1'b0);
	storm(1'b0, 600); storm(1'b1, 200);
	$display("CPU storm: %0d writes, %0d reads; %0d changes of the video clock", storm_wr, storm_rd, switches);
	if (storm_wr < 20000 || storm_rd < 20000 || (SWITCH != 0 && switches < 100)) begin bad = bad + 1; $display("FAIL the storm did not run"); end
	$display("pcxtega_vram_tb: %s, %0d video clocks, %0d raster and %0d CPU differences", bad + bad_cpu ? "FAIL" : "PASS", compared, bad, bad_cpu);
	$finish;
end
initial begin #(64'd3_000_000_000_000) $display("pcxtega_vram_tb: FAIL, timeout"); $finish; end
endmodule
