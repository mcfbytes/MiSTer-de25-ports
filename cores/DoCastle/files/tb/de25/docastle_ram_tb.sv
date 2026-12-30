// SPDX-License-Identifier: GPL-3.0-or-later
// docastle_rom: a whole download with gaps and with addresses past the end, then reads on every port. docastle_video: random tiles, colours,
// sprites and graphics; the CPU's writes hunt the sprite scan and the tile being drawn; crowded lines, both flips, the soccer
// layout, short lines that cut the scan off, resets. The state machine and its addresses are compared on every clock, the colour at each dot.
`timescale 1ns/1ps
module docastle_ram_tb;
reg clk = 0; always #10 clk = ~clk;
int unsigned bad = 0, seen = 0, x = 32'h2545F491, hits = 0, late = 0, front = 0, cut = 0;
function automatic int unsigned rnd(); x ^= x << 13; x ^= x >> 17; x ^= x << 5; return x; endfunction
task automatic no(input string s); bad++; if (bad < 6) $display("FAIL at %0t: %s", $time, s); endtask

reg dl = 0, wr = 0; reg [7:0] ix = 0, ld = 0; reg [24:0] la = 0; reg [15:0] a0 = 0, a5 = 0; reg [13:0] a1 = 0, a3 = 0; reg [8:0] a2 = 0, a6 = 0; reg [16:0] a4 = 0;
wire [55:0] q0, q1;
`define R(n) (.clk(clk), .ioctl_download(dl), .ioctl_wr(wr), .ioctl_index(ix), .ioctl_addr(la), .ioctl_dout(ld), .main_addr(a0), .main_q(q``n[7:0]), .sub_addr(a1), .sub_q(q``n[15:8]), \
	.sprite_cpu_addr(a2), .sprite_cpu_q(q``n[23:16]), .char_addr(a3), .char_q(q``n[31:24]), .sprite_gfx_addr(a4), .sprite_gfx_q(q``n[39:32]), .adpcm_addr(a5), .adpcm_q(q``n[47:40]), \
	.prom_addr(a6), .prom_q(q``n[55:48]))
rom_de10     r0 `R(0);
docastle_rom r1 `R(1);
always @(negedge clk) if (q0 !== q1) no($sformatf("ROM ports %h, the DE10's %h", q1, q0));

reg reset = 1, ce = 0, flip = 0, low = 0, soc = 0, vw = 0, cw = 0, sw = 0, rw = 0; reg [9:0] va = 0, ca = 0; reg [7:0] vd = 0, cd = 0, sd = 0, rd = 0; reg [8:0] sa = 0; reg [4:0] ra = 0;
wire [13:0] cha [0:1]; wire [16:0] ga [0:1]; wire [7:0] pa [0:1], cq [0:1], vq [0:1]; reg [7:0] chq [0:1], gq [0:1], pq [0:1]; wire [23:0] rgb [0:1]; wire [32:0] mis [0:1];
`define V(n) (.clk(clk), .reset(reset), .ce_pix(ce), .cursor_irq_mode(1'b0), .pcb_framebuffer(1'b0), .flipscreen(flip), .low_pen_priority(low), .soccer_sprites(soc), \
	.video_cpu_addr(va), .video_cpu_din(vd), .video_cpu_we(vw), .video_cpu_q(vq[n]), .color_cpu_addr(ca), .color_cpu_din(cd), .color_cpu_we(cw), .color_cpu_q(cq[n]), \
	.sprite_cpu_addr(sa), .sprite_cpu_din(sd), .sprite_cpu_we(sw), .pcb_sprite_addr(9'd0), .pcb_sprite_din(8'd0), .pcb_sprite_we(1'b0), \
	.cf_dram_address(16'd0), .cf_dram_strobe(1'b0), .cf_dram_column(1'b0), .cf_dram_y(8'd0), .cf_dram_x(8'd0), .cf_palette(5'd0), .cf_flip_x(1'b0), .cf_flip_y(1'b0), \
	.cf_plus_one(1'b0), .cf_serial_invert(1'b0), .char_addr(cha[n]), .char_q(chq[n]), .sprite_gfx_addr(ga[n]), .sprite_gfx_q(gq[n]), .prom_addr(pa[n]), .prom_q(pq[n]), \
	.crtc_reg(ra), .crtc_data(rd), .crtc_we(rw), .r(rgb[n][23:16]), .g(rgb[n][15:8]), .b(rgb[n][7:0]), .hs(mis[n][0]), .vs(mis[n][1]), .hblank(mis[n][2]), .vblank(mis[n][3]), \
	.main_irq_n(mis[n][4]), .sub_irq_req(mis[n][5]), .sprite_nmi_req(mis[n][6]), .h_count_debug(mis[n][15:7]), .v_count_debug(mis[n][24:16]), .cursor_debug(mis[n][25]), \
	.renderer_busy_debug(mis[n][26]), .renderer_overrun_debug(mis[n][27]))
video_de10     v0 `V(0);
docastle_video v1 `V(1);
assign mis[0][32:28] = 0, mis[1][32:28] = 0;
function automatic [7:0] rom(input [16:0] a, input int k); automatic int unsigned h = (32'(a) + 32'(k) * 77773) * 32'h9E3779B1; return h[31:24] ^ h[15:8]; endfunction
always @(posedge clk) for (int k = 0; k < 2; k++) begin chq[k] <= rom({3'd0, cha[k]}, 1); gq[k] <= rom(ga[k], 2); pq[k] <= rom({9'd0, pa[k]}, 3); end
always @(negedge clk) begin
	seen++;
	if ({mis[0], cha[0], ga[0], vq[0], cq[0], v0.render_state, v0.scan_index} !== {mis[1], cha[1], ga[1], vq[1], cq[1], v1.render_state, v1.scan_index}) no("the state machine or an address");
	if (v0.entry_data !== v1.entry_data) no("the sprite list");
	if (ce && !mis[0][2] && !mis[0][3] && rgb[0] !== rgb[1]) no($sformatf("a dot %h, the DE10's %h", rgb[1], rgb[0]));
	if (sw && sa[8:2] == v1.scan_next && v1.render_state == 2) hits++;
	if (ce && v0.use_sprite) front++; if (mis[0][27]) cut = 1;
end
int unsigned t = 0, frame = 0; reg vsq = 0;
initial begin
	for (int p = 0; p < 2; p++) begin
		for (int i = 0; i < 25'h48400 + 3000; i++) begin
			@(posedge clk); dl <= 1; ix <= p == 1 && (rnd() & 63) == 0 ? 8'd1 : 8'd0; wr <= (rnd() & 7) != 0; ld <= 8'(rnd()); la <= i < 25'h48400 + 600 ? 25'(i) : 25'(rnd() % (p ? 32'h50000 : 32'h48500));
			a0 <= 16'(rnd()); a1 <= 14'(rnd()); a2 <= 9'(rnd()); a3 <= 14'(rnd()); a4 <= 17'(rnd()); a5 <= 16'(rnd()); a6 <= 9'(rnd());
		end
		@(posedge clk) wr <= 0; dl <= 0;
		for (int i = 0; i < 131072; i++) begin @(posedge clk); a0 <= 16'(i); a1 <= 14'(i); a2 <= 9'(i); a3 <= 14'(i); a4 <= 17'(i); a5 <= 16'(i); a6 <= 9'(i); end
	end
	@(posedge clk) reset <= 1;
	repeat (20) @(posedge clk); reset <= 0;
	while (frame < 14) begin
		@(posedge clk); t <= t + 1; ce <= t % 10 == 0; vsq <= mis[0][1];
		if (mis[0][1] && !vsq) begin
			frame <= frame + 1; {flip, low, soc} <= 3'(rnd());
			ra <= 0; rd <= frame == 8 ? 8'h15 : 8'h26; rw <= 1;                      // one frame of short lines
		end else rw <= 0;
		reset <= frame > 11 && (rnd() & 20'hFFFFF) == 0;
		vw <= (rnd() & 7) == 0; va <= rnd() & 1 ? v0.tile_addr : 10'(rnd()); vd <= 8'(rnd());
		cw <= (rnd() & 7) == 0; ca <= rnd() & 1 ? v0.tile_addr : 10'(rnd()); cd <= 8'(rnd());
		// odd frames: all sprites near one line; else anywhere. A quarter of the writes goes to the entry the scan is at or comes to
		sw <= (rnd() & (frame & 2 ? 31 : 3)) == 0; sa <= rnd() & 3 ? 9'(rnd()) : {v0.scan_index - 7'(rnd() & 1), 2'(rnd())}; sd <= frame & 1 ? 8'(100 + (rnd() & 15)) : 8'(rnd());
	end
	$display("%s docastle_ram: %0d clocks, %0d differ, %0d writes to the entry being read, %0d sprite dots, a cut line %0d", bad == 0 && hits > 200 && front > 20000 && cut ? "PASS" : "FAIL", seen, bad, hits, front, cut);
	$finish;
end
endmodule
