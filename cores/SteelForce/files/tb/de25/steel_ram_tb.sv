// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/steel_ram.sh: each module whose RAM has a DE25 form beside its DE10 text (*_de10), random traffic on both.
// STEEL_SDP_X turns a word over where the block RAM leaves the read undefined, so a user who looks at one is seen.
`timescale 1ns/1ps
module steel_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer s = 7, wrong = 0, reads = 0, forwards = 0, hits = 0, i, seen = 0;
reg rst = 1, on = 0;
task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong < 12) $display("FAIL %0s at %0t", w, $time); end endtask
`define EQ(a, b, w) if ((a) !== (b)) fail(w);

// ---- work RAM: CPU, sprite copy, scores and video, all on a few words
reg cv = 0, cw = 0, de = 0, ve = 0, he = 0, hw = 0, mr = 1; reg [23:0] ca = 0, ha = 0; reg [15:0] cd = 0; reg [1:0] cl = 0; reg [16:0] da = 0, va = 0; reg [7:0] hd = 0;
wire r1, r0, g1, g0; wire [15:0] q1, q0, d1, d0, v1, v0; wire [7:0] h1, h0;
`define MEM(n) .clk(clk), .reset(rst), .mortalr(mr), .cpu_valid(cv), .cpu_write(cw), .cpu_addr(ca), .cpu_wdata(cd), .cpu_lanes(cl), .cpu_ready(r``n), .cpu_write_grant(g``n), \
	.cpu_rdata(q``n), .rom_req(), .rom_word_addr(), .rom_ready(1'b0), .rom_rdata(16'd0), .dma_en(de), .dma_word_addr(da), .dma_rdata(d``n), .video_en(ve), .video_word_addr(va), \
	.video_rdata(v``n), .hs_en(he), .hs_write(hw), .hs_addr(ha), .hs_din(hd), .hs_dout(h``n)
steel_memory      #(.HISCORE_PORT(1)) mn(`MEM(1));
steel_memory_de10 #(.HISCORE_PORT(1)) mo(`MEM(0));
reg was_dma = 0, was_hs = 0, was_v = 0;
always @(posedge clk) begin was_dma <= de; was_hs <= he && !hw && !de; if (ve) was_v <= 1; end
always @(negedge clk) if (on) begin
	`EQ({r1, g1}, {r0, g0}, "work RAM, a handshake")
	if (cv && r0 && !cw) begin reads = reads + 1; `EQ(q1, q0, "work RAM, CPU data") end
	if (was_dma) begin `EQ(d1, d0, "work RAM, sprite copy") end
	if (was_hs) begin `EQ(h1, h0, "work RAM, scores") end
	if (was_v) begin `EQ(v1, v0, "work RAM, video") end
	if (|mo.forward_lanes) forwards = forwards + 1;
	// the CPU holds its request until the answer, then lets go for a clock; the copy runs only while it is quiet
	if (cv && r0) cv = 0;
	else if (!cv && !de) begin cv = $random(s); cw = $random(s); ca = 24'h100000 + (($random(s) & 3) << 16) + ($random(s) & 24'h1e); cl = $random(s); cd = $random(s); if (cl == 0) cl = 3; end
	de = !cv && ($random(s) & 3) == 0; da = (($random(s) & 3) << 15) + ($random(s) & 15);
	he = !cv && ($random(s) & 3) == 0; hw = $random(s); hd = $random(s); ha = 24'h100000 + (($random(s) & 3) << 16) + ($random(s) & 31);
	ve = $random(s); va = (cv && ($random(s) & 1)) ? ca[17:1] : (($random(s) & 3) << 15) + ($random(s) & 15);
end

// ---- palette: writes into the bank that is being copied, and pixels
reg la = 0, pw = 0, pe = 0; reg [10:0] pa = 0, pi = 0; reg [15:0] pd = 0; reg [1:0] pl = 0; wire p1, p0; wire [23:0] c1, c0;
`define PAL(n) .clk(clk), .reset(rst), .latch(la), .cpu_we(pw), .cpu_addr(pa), .cpu_data(pd), .cpu_lanes(pl), .pixel_en(pe), .pixel_index(pi), .rgb_valid(p``n), .rgb(c``n)
steel_palette pn(`PAL(1)); steel_palette_de10 po(`PAL(0));
always @(negedge clk) if (on) begin
	`EQ(p1, p0, "palette, valid") if (p0) begin `EQ(c1, c0, "palette, colour") end
	la = ($time % 60000) < 10; pw = $random(s); pd = $random(s); pl = $random(s);
	pa = ($random(s) & 1) ? po.count + ($random(s) & 1) : $random(s);
	pe = !po.copying && !po.wr && $random(s); pi = $random(s) & 11'h7ff;            // the copy runs in vertical blanking, when no pixel is looked up
end

// ---- the EEPROM's two ports, the scores' two ports: a read of a word the other port writes gets the new one here, the old one there
reg [5:0] a0 = 0, a1 = 0; reg [15:0] e0 = 0, e1 = 0; reg w0 = 0, w1 = 0; wire [15:0] n0, n1, o0, o1;
jt9346_dual_ram      #(.DW(16), .AW(6)) en(.clk0(clk), .clk1(clk), .data0(e0), .addr0(a0), .we0(w0), .q0(n0), .data1(e1), .addr1(a1), .we1(w1), .q1(n1));
jt9346_dual_ram_de10 #(.DW(16), .AW(6)) eo(.clk0(clk), .clk1(clk), .data0(e0), .addr0(a0), .we0(w0), .q0(o0), .data1(e1), .addr1(a1), .we1(w1), .q1(o1));
wire [7:0] x0, x1, y0, y1;
dpram_hs      #(.dWidth(8), .aWidth(6)) hn(.clk(clk), .addr_a(a0), .we_a(w0), .d_a(e0[7:0]), .q_a(x0), .addr_b(a1), .we_b(w1), .d_b(e1[7:0]), .q_b(x1));
dpram_hs_de10 #(.dWidth(8), .aWidth(6)) ho(.clk(clk), .addr_a(a0), .we_a(w0), .d_a(e0[7:0]), .q_a(y0), .addr_b(a1), .we_b(w1), .d_b(e1[7:0]), .q_b(y1));
reg k0 = 0, k1 = 0, z0 = 0, z1 = 0; reg [15:0] l0 = 0, l1 = 0;
always @(posedge clk) begin k0 <= w1 && !w0 && a0 == a1; k1 <= w0 && !w1 && a0 == a1; z0 <= w0; z1 <= w1; l0 <= e0; l1 <= e1; if (w0 ^ w1 && a0 == a1) hits <= hits + 1; end
always @(negedge clk) if (on) begin
	`EQ(n0, (z0 ? l0 : k0 ? l1 : o0), "EEPROM, chip side") `EQ(n1, (z1 ? l1 : k1 ? l0 : o1), "EEPROM, host side")
	`EQ(x0, (k0 ? l1[7:0] : y0), "scores, port a") `EQ(x1, (k1 ? l0[7:0] : y1), "scores, port b")
	a0 = $random(s) & 15; a1 = $random(s) & 15; e0 = $random(s); e1 = $random(s); w0 = ($random(s) & 3) == 0; w1 = ($random(s) & 3) == 0 && !(w0 && a0 == a1);
end

// ---- the credits' ROM: every address on both ports, with the enable coming and going
reg ce = 1; reg [11:0] ma = 0; reg [5:0] ro = 0; reg [7:0] fa = 0; wire [5:0] u1, u0; wire [4:0] f1, f0;
credits_rom      cn(.clk(clk), .ce(ce), .map_addr(ma), .row(ro), .font_addr(fa), .cell_q(u1), .font_q(f1));
credits_rom_de10 co(.clk(clk), .ce(ce), .map_addr(ma), .row(ro), .font_addr(fa), .cell_q(u0), .font_q(f0));
always @(negedge clk) if (on) begin
	`EQ({u1, f1}, {u0, f0}, "the credits' ROM")
	if (u0[4:0] != 0) seen = seen + 1;
	if (ce) begin ma = ma + 12'd1; fa = fa + 8'd1; if (fa == 0) ro = ro + 6'd1; end
	ce = ($random(s) & 3) != 0;
end

initial begin
	#1; for (i = 0; i < 64; i = i + 1) begin en.mem[i] = 0; eo.mem[i] = 0; hn.ram[i] = 0; ho.ram[i] = 0; end
	// every RAM is written before it is compared: the DE10's have no contents at first
	repeat (4) @(negedge clk); rst = 0; mr = 1; cl = 3; pl = 3; pw = 1;
	for (i = 0; i < 4096; i = i + 1) begin
		cv = 1; cw = 1; cd = i * 40503; ca = 24'h100000 + ((i % 3) << 16) + ((i / 3) % 32) * 2; pa = i; pd = cd;
		@(negedge clk); while (!r0) @(negedge clk); cv = 0; @(negedge clk);
	end
	pw = 0; la = 1; @(negedge clk); la = 0; repeat (5000) @(negedge clk);
	de = 1; da = 0; ve = 1; va = 0; ca = 24'h100000; repeat (3) @(negedge clk); de = 0;
	on = 1; repeat (400000) @(negedge clk);
	if (wrong == 0 && reads > 20000 && forwards > 1000 && hits > 1000 && seen > 1000) $display("PASS steel_ram: %0d CPU reads, %0d video reads of a word being written, %0d on the two-port RAMs", reads, forwards, hits);
	else $display("FAIL steel_ram: %0d wrong (%0d reads, %0d forwards, %0d hits, %0d letters)", wrong, reads, forwards, hits, seen);
	$finish;
end
endmodule
