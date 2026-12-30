// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/airbustr_ram.sh: each module whose RAM has a DE25 form, and screen_rotate, beside its DE10 text (*_de10), random traffic on both.
`timescale 1ns/1ps
module airbustr_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer s = 7, wrong = 0, reads = 0, same = 0, hits = 0, seen = 0, rows = 0, i, k;
reg rst = 1, on = 0;
task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong < 12) $display("FAIL %0s at %0t", w, $time); end endtask
`define EQ(a, b, w) if ((a) !== (b)) fail(w);

// ---- the three CPUs' RAMs and the renderer's reads, now and then of the word that is being written
reg rv = 0, rw = 0, co = 0; reg [1:0] rc = 0; reg [15:0] ra = 16'hC000; reg [7:0] rd = 0; reg [8:0] oa = 0; reg [9:0] ta = 0, fa_ = 0, pa = 0;
wire i1, i0, r1, r0, v1, v0; wire [7:0] q1, q0; wire [63:0] o1, o0; wire [47:0] t1, t0;
`define MEM(n) .clk(clk), .reset(rst), .calc1_present(1'b1), .clear_objects(co), .init_done(i``n), .idle(), .req_valid(rv), .req_ready(r``n), .req_cpu(rc), .req_write(rw), .req_addr(ra), \
	.req_data(rd), .rsp_valid(v``n), .rsp_data(q``n), .calc1_watchdog(), .object_addr(oa), .object_data(o``n), .bg_tile_addr(ta), .bg_tile_code(t``n[7:0]), .bg_tile_attr(t``n[15:8]), \
	.fg_tile_addr(fa_), .fg_tile_code(t``n[23:16]), .fg_tile_attr(t``n[31:24]), .palette_addr(pa), .palette_data(t``n[47:32])
airbustr_memory      mn(`MEM(1));
airbustr_memory_de10 mo(`MEM(0));
always @(negedge clk) if (on) begin
	`EQ({i1, r1, v1}, {i0, r0, v0}, "memory, a handshake")
	if (v0) begin reads = reads + 1; `EQ(q1, q0, "memory, a CPU's data") end
	`EQ(o1, o0, "memory, a sprite") `EQ(t1, t0, "memory, a tile or a colour")
	#1 rv = 0; oa = $random(s); ta = $random(s); fa_ = $random(s); pa = $random(s); pa = pa % 768; co = ($time % 2000000) < 12000;
	if (r0 && ($random(s) & 3)) begin
		rv = 1; rw = $random(s); rd = $random(s); rc = $random(s); if (rc == 3) rc = 1;
		ra = 16'hC000 + ($random(s) & 16'h3FFF); if ($random(s) & 1) ra = ra & 16'hFF0F;
		if (rw && ($random(s) & 1)) begin
			same = same + 1; oa = {ra[11], ra[7:0]}; ta = ra[9:0]; fa_ = ra[9:0]; if (ra[15:12] == 4'hD && ra[11:0] < 12'h600) pa = ra[10:1];
		end
	end
end

// ---- the turned picture: random pictures of a few sizes, both turns and 180 degrees, the consumer's blanking at its own rate
reg ce_ = 0, pde = 0, pvs = 0, fv = 0; reg [1:0] mode = 0; reg [23:0] px = 0; wire [195:0] z1, z0; integer x = 0, y = 0, w = 9, h = 7, pics = 0;
`define ROT(n) .CLK_VIDEO(clk), .CE_PIXEL(ce_), .VGA_R(px[7:0]), .VGA_G(px[15:8]), .VGA_B(px[23:16]), .VGA_HS(1'b0), .VGA_VS(pvs), .VGA_DE(pde), .rotate_ccw(mode[0]), .no_rotate(mode[1]), .flip(mode[1]), \
	.video_rotated(z``n[0]), .FB_EN(z``n[1]), .FB_FORMAT(z``n[6:2]), .FB_WIDTH(z``n[18:7]), .FB_HEIGHT(z``n[30:19]), .FB_BASE(z``n[62:31]), .FB_STRIDE(z``n[76:63]), .FB_VBL(fv), .FB_LL(1'b0), \
	.DDRAM_CLK(), .DDRAM_BUSY(1'b0), .DDRAM_BURSTCNT(z``n[84:77]), .DDRAM_ADDR(z``n[113:85]), .DDRAM_DIN(z``n[177:114]), .DDRAM_BE(z``n[185:178]), .DDRAM_WE(z``n[186]), .DDRAM_RD(z``n[187])
airbustr_screen_rotate      gn(`ROT(1)); assign z1[195:188] = 0;
airbustr_screen_rotate_de10 go(`ROT(0)); assign z0[195:188] = 0;
always @(negedge clk) if (on) begin
	if (z1 !== z0) fail("the turned picture");
	if (z0[186]) rows = rows + 1;
	ce_ = !ce_; fv = ($time % 7777) < 1000;
	if (ce_) begin
		px = $random(s); pde = x < w && y < h; pvs = y == h + 1;
		x = x + 1; if (x == w + 4) begin x = 0; y = y + 1; if (y == h + 3) begin y = 0; pics = pics + 1; if (pics % 5 == 0) begin mode = $random(s); w = 8 + ($random(s) & 31); h = 5 + ($random(s) & 31); end end end
	end
end

// ---- the scores' two ports: a read of a word the other port writes gets the new one here, the old one there
reg [5:0] b0 = 0, b1 = 0; reg [7:0] e0 = 0, e1 = 0; reg w0 = 0, w1 = 0; wire [7:0] x0, x1, y0, y1;
dpram_hs      #(.dWidth(8), .aWidth(6)) hn(.clk(clk), .addr_a(b0), .we_a(w0), .d_a(e0), .q_a(x0), .addr_b(b1), .we_b(w1), .d_b(e1), .q_b(x1));
dpram_hs_de10 #(.dWidth(8), .aWidth(6)) ho(.clk(clk), .addr_a(b0), .we_a(w0), .d_a(e0), .q_a(y0), .addr_b(b1), .we_b(w1), .d_b(e1), .q_b(y1));
reg k0 = 0, k1 = 0; reg [7:0] l0 = 0, l1 = 0;
always @(posedge clk) begin k0 <= w1 && !w0 && b0 == b1; k1 <= w0 && !w1 && b0 == b1; l0 <= e0; l1 <= e1; if (w0 ^ w1 && b0 == b1) hits <= hits + 1; end
always @(negedge clk) if (on) begin
	`EQ(x0, (k0 ? l1 : y0), "scores, port a") `EQ(x1, (k1 ? l0 : y1), "scores, port b")
	b0 = $random(s) & 15; b1 = $random(s) & 15; e0 = $random(s); e1 = $random(s); w0 = ($random(s) & 3) == 0; w1 = ($random(s) & 3) == 0 && !(w0 && b0 == b1);
end

// ---- the credits' ROM: every address on both ports, with the enable coming and going
reg ce = 1; reg [11:0] ma = 0; reg [5:0] ro = 0; reg [7:0] fa = 0; wire [5:0] u1, u0; wire [4:0] f1, f0;
credits_rom      dn(.clk(clk), .ce(ce), .map_addr(ma), .row(ro), .font_addr(fa), .cell_q(u1), .font_q(f1));
credits_rom_de10 dd(.clk(clk), .ce(ce), .map_addr(ma), .row(ro), .font_addr(fa), .cell_q(u0), .font_q(f0));
always @(negedge clk) if (on) begin
	`EQ({u1, f1}, {u0, f0}, "the credits' ROM")
	if (u0[4:0] != 0) seen = seen + 1;
	if (ce) begin ma = ma + 12'd1; fa = fa + 8'd1; if (fa == 0) ro = ro + 6'd1; end
	ce = ($random(s) & 3) != 0;
end

initial begin
	#1; for (i = 0; i < 64; i = i + 1) begin hn.ram[i] = 0; ho.ram[i] = 0; end
	repeat (1400) @(negedge clk); rst = 0;
	while (!i0) @(negedge clk);
	repeat (4) @(negedge clk); on = 1; repeat (1200000) @(negedge clk);
	if (wrong == 0 && reads > 100000 && same > 10000 && hits > 1000 && seen > 1000 && rows > 100000)
		$display("PASS airbustr_ram: %0d CPU reads, %0d writes under a renderer's read, %0d pixels turned, %0d meetings on the two-port RAM", reads, same, rows, hits);
	else $display("FAIL airbustr_ram: %0d wrong (%0d reads, %0d writes, %0d pixels turned, %0d hits, %0d letters)", wrong, reads, same, rows, hits, seen);
	$finish;
end
endmodule
