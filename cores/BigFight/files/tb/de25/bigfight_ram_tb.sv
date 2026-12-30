// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/bigfight_ram.sh: each RAM module that has a DE25 form beside its DE10 text (*_de10), random traffic on a few words of both.
// BIGFIGHT_RAM_X turns a word over where the block RAM leaves the read undefined; the traffic keeps each module's own contract.
`timescale 1ns/1ps
module bigfight_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer s = 7, wrong = 0, reads = 0, hits = 0, holds = 0, i;
reg on = 0;
task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong < 12) $display("FAIL %0s at %0t", w, $time); end endtask
`define EQ(a, b, w) if ((a) !== (b)) fail(w);

// ---- one byte plane of the work RAM: port A never reads while it writes, port B never reads the word being written
reg [7:0] pa = 0, pb = 0, pd = 0; reg pw = 0, pr = 0, pv = 0; wire [7:0] qa1, qb1, qa0, qb0;
bigfight_work_ram_plane      #(.ADDR_BITS(8)) pn(.clk(clk), .a_address(pa), .a_write(pw), .a_wdata(pd), .a_read(pr), .a_rdata(qa1), .b_address(pb), .b_read(pv), .b_rdata(qb1));
bigfight_work_ram_plane_de10 #(.ADDR_BITS(8)) po(.clk(clk), .a_address(pa), .a_write(pw), .a_wdata(pd), .a_read(pr), .a_rdata(qa0), .b_address(pb), .b_read(pv), .b_rdata(qb0));
always @(negedge clk) if (on) begin
	`EQ(qa1, qa0, "work RAM, port A") `EQ(qb1, qb0, "work RAM, port B")
	if (pr || pv) reads = reads + 1; else holds = holds + 1;
	pa = $random(s) & 15; pb = $random(s) & 15; pd = $random(s); pw = $random(s); pr = !pw && ($random(s) & 1); pv = ($random(s) & 1) && !(pw && pa == pb);
end

// ---- the line buffers with byte enables: any traffic, a read of the word being written gives the old one on both boards
reg te = 0, re = 0; reg [6:0] ta = 0, tr = 0; reg [63:0] td = 0; reg [7:0] tb = 0; wire [63:0] t1, t0; wire [31:0] s1, s0;
bigfight_tile_packed_ram        tn(.clk(clk), .wr_en(te), .rd_en(re), .wr_addr(ta), .rd_addr(tr), .wr_data(td), .wr_byteena(tb), .rd_data(t1));
bigfight_tile_packed_ram_de10   to(.clk(clk), .wr_en(te), .rd_en(re), .wr_addr(ta), .rd_addr(tr), .wr_data(td), .wr_byteena(tb), .rd_data(t0));
bigfight_sprite_packed_ram      sn(.clk(clk), .wr_en(te), .rd_en(re), .wr_addr(ta), .rd_addr(tr), .wr_data(td[31:0]), .wr_byteena(tb[3:0]), .rd_data(s1));
bigfight_sprite_packed_ram_de10 so(.clk(clk), .wr_en(te), .rd_en(re), .wr_addr(ta), .rd_addr(tr), .wr_data(td[31:0]), .wr_byteena(tb[3:0]), .rd_data(s0));
always @(negedge clk) if (on) begin
	`EQ(t1, t0, "tile line buffer") `EQ(s1, s0, "sprite line buffer")
	if (te && re && ta == tr) hits = hits + 1;
	te = $random(s); re = $random(s); ta = $random(s) & 7; tr = $random(s) & 7; td = {$random(s), $random(s)}; tb = $random(s);
end

// ---- the MLABs, one row and 32 rows of 32 words: read without a clock, from the clock after the write on
reg mw = 0; reg [9:0] ma = 0, mr = 0; reg [18:0] md = 0; wire [18:0] m1, m0, n1, n0;
bigfight_mlab_dp      #(.WIDTH(19), .DEPTH_BITS(10)) mn(.clk(clk), .we(mw), .waddr(ma), .wdata(md), .raddr(mr), .rdata(m1));
bigfight_mlab_dp_de10 #(.WIDTH(19), .DEPTH_BITS(10)) mo(.clk(clk), .we(mw), .waddr(ma), .wdata(md), .raddr(mr), .rdata(m0));
bigfight_mlab_dp      #(.WIDTH(19), .DEPTH_BITS(3)) ln(.clk(clk), .we(mw), .waddr(ma[2:0]), .wdata(md), .raddr(mr[2:0]), .rdata(n1));
bigfight_mlab_dp_de10 #(.WIDTH(19), .DEPTH_BITS(3)) lo(.clk(clk), .we(mw), .waddr(ma[2:0]), .wdata(md), .raddr(mr[2:0]), .rdata(n0));
always @(negedge clk) if (on) begin
	mw = $random(s); ma = $random(s) & 10'h063; md = $random(s); mr = $random(s) & 10'h063;
	#1 `EQ(m1, m0, "MLAB, 1024 words") `EQ(n1, n0, "MLAB, 8 words")
end

// ---- the scores' two RAMs: a read of a word that the other port writes gets the new one here, the old one there
reg [5:0] a0 = 0, a1 = 0, aw = 0; reg [7:0] e0 = 0, e1 = 0; reg w0 = 0, w1 = 0, wr = 0; wire [7:0] x0, x1, y0, y1, u1, u0; wire [15:0] v1, v0;
dpram_hs      #(.dWidth(8), .aWidth(6)) hn(.clk(clk), .addr_a(a0), .we_a(w0), .d_a(e0), .q_a(x0), .addr_b(a1), .we_b(w1), .d_b(e1), .q_b(x1));
dpram_hs_de10 #(.dWidth(8), .aWidth(6)) ho(.clk(clk), .addr_a(a0), .we_a(w0), .d_a(e0), .q_a(y0), .addr_b(a1), .we_b(w1), .d_b(e1), .q_b(y1));
bigfight_hs_dump_ram      #(.aWidth(6)) dn(.clk(clk), .addr_a(a0), .addr_b(a1), .wide_addr(aw), .wide_read(wr), .d_a(e0), .d_b(e1), .we_a(w0), .we_b(w1), .q_b(u1), .wide_q(v1));
bigfight_hs_dump_ram_de10 #(.aWidth(6)) do_(.clk(clk), .addr_a(a0), .addr_b(a1), .wide_addr(aw), .wide_read(wr), .d_a(e0), .d_b(e1), .we_a(w0), .we_b(w1), .q_b(u0), .wide_q(v0));
reg k0 = 0, k1 = 0, z = 0; reg [7:0] l0 = 0, l1 = 0;
always @(posedge clk) begin k0 <= w1 && !w0 && a0 == a1; k1 <= w0 && !w1 && a0 == a1; z <= wr; l0 <= e0; l1 <= e1; if ((w0 ^ w1) && a0 == a1) hits <= hits + 1; end
always @(negedge clk) if (on) begin
	`EQ(x0, (k0 ? l1 : y0), "scores, port a") `EQ(x1, (k1 ? l0 : y1), "scores, port b")
	if (z) begin `EQ(v1, v0, "score file, a word for the HPS") end else begin `EQ(u1, (k1 ? l0 : u0), "score file, port b") end
	a0 = $random(s) & 15; a1 = $random(s) & 15; aw = $random(s) & 15; e0 = $random(s); e1 = $random(s);
	wr = ($random(s) & 3) == 0; w0 = !wr && ($random(s) & 3) == 0; w1 = !wr && ($random(s) & 3) == 0 && !(w0 && a0 == a1);
end

initial begin
	repeat (2) @(negedge clk);
	for (i = 0; i < 1024; i = i + 1) begin              // every word written before it is compared, then one read
		pw = 1; pa = i; pd = i * 37; te = 1; ta = (i % 80); td = {4{i[15:0]}} * 40503; tb = 8'hff; mw = 1; ma = i; md = i * 509;
		w0 = 1; a0 = i; e0 = i * 5; @(negedge clk);
	end
	pw = 0; te = 0; mw = 0; w0 = 0; pr = 1; pv = 1; re = 1; @(negedge clk); pr = 0; pv = 0; re = 0; @(negedge clk);
	on = 1; repeat (300000) @(negedge clk);
	if (wrong == 0 && reads > 20000 && holds > 20000 && hits > 5000) $display("PASS bigfight_ram: %0d reads, %0d clocks held, %0d reads of a word being written", reads, holds, hits);
	else $display("FAIL bigfight_ram: %0d wrong (%0d reads, %0d holds, %0d hits)", wrong, reads, holds, hits);
	$finish;
end
endmodule
