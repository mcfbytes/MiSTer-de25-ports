// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/thunderjaws_ram.sh: each module whose RAMs have a DE25 form beside its DE10 text (*_de10), random traffic on both.
// thunderjaws_sdp gives X where the block RAM leaves a read undefined, so an X that is looked at is seen.
`timescale 1ns/1ps
module thunderjaws_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer s = 7, wrong = 0, reads = 0, saved = 0, hits = 0, i;
reg rst = 1, on = 0;
task fail(input [8*48:1] w); begin wrong = wrong + 1; if (wrong < 12) $display("FAIL %0s at %0t", w, $time); end endtask
`define EQ(a, b, w) if ((a) !== (b)) fail(w);

// ---- video RAM: CPU, auxiliary and object ports, a snapshot every 9000 clocks
reg snap = 0, v = 0, rd = 0, ae = 0, xv = 0, xs = 0, mv = 0; reg [14:0] va = 0, xa = 0, ma = 0; reg [1:0] vl = 0; reg [15:0] vd = 0; reg [7:0] am = 0, al = 0;
wire i1, i0, f1, f0, r1, r0, p1, p0, xr1, xr0, xp1, xp0, mr1, mr0, mp1, mp0; wire [15:0] q1, q0, x1, x0, t1, t0; wire [63:0] m1, m0;
`define VR(n) .clk_sys(clk), .init_reset(rst), .snapshot_start(snap), .aux_snapshot(xs), .snapshot_initialized(i``n), .snapshot_fault(f``n), \
	.request_valid(v), .request_ready(r``n), .word_address(va), .request_read(rd), .request_lanes(vl), .request_data(vd), .attribute_enable(ae), \
	.attribute_msb(am), .attribute_lsb(al), .response_valid(p``n), .response_data(q``n), .aux_valid(xv), .aux_ready(xr``n), .aux_address(xa), \
	.aux_response_valid(xp``n), .aux_response_data(x``n), .aux_attribute_data(t``n), .mo_valid(mv), .mo_ready(mr``n), .mo_address(ma), \
	.mo_response_valid(mp``n), .mo_response_data(m``n)
thunderjaws_video_ram_packed      #(.SNAPSHOT_ENABLE(1)) vn(`VR(1));
thunderjaws_video_ram_packed_de10 #(.SNAPSHOT_ENABLE(1)) vo(`VR(0));
reg was_read = 0;
always @(posedge clk) if (v && r0) was_read <= rd;
always @(negedge clk) if (on) begin
	`EQ({i1, f1, r1, p1, xr1, xp1, mr1, mp1}, {i0, f0, r0, p0, xr0, xp0, mr0, mp0}, "video RAM, a handshake")
	if (p0 && was_read) begin reads = reads + 1; `EQ(q1, q0, "video RAM, CPU data") end
	if (xp0) begin `EQ({x1, t1}, {x0, t0}, "video RAM, auxiliary data") end
	if (mp0) begin `EQ(m1, m0, "video RAM, object data") end
	snap = ($time % 90000) < 10; v = $random(s); rd = $random(s); vl = $random(s); vd = $random(s); ae = $random(s); am = $random(s); al = $random(s);
	va = $random(s) & 15'h701f; xa = $random(s) & 15'h701f; ma = $random(s) & 15'h701f; xv = $random(s); xs = $random(s); mv = $random(s);
end

// ---- palette, shared RAM, EEPROM: the same requests on three modules
reg [3:0] rv = 0; reg pr = 0, ul = 0, rs = 0, lw = 0; reg [14:0] pa = 0; reg [1:0] pl = 0; reg [15:0] pd = 0; reg [10:0] ra = 0, la = 0, da = 0; reg [7:0] ld = 0;
wire pi1, pi0, pf1, pf0, py1, py0, pv1, pv0, sy1, sy0, sv1, sv0, ey1, ey0, ev1, ev0, eu1, eu0, ew1, ew0;
wire [15:0] pq1, pq0, pc1, pc0, sq1, sq0, eq1, eq0; wire [7:0] ed1, ed0;
`define PA(n) .clk_sys(clk), .init_reset(rst), .request_valid(rv[0]), .snapshot_start(snap), .snapshot_initialized(pi``n), .snapshot_fault(pf``n), \
	.request_ready(py``n), .word_address(pa[10:0]), .request_read(pr), .request_lanes(pl), .request_data(pd), .response_valid(pv``n), \
	.response_data(pq``n), .render_address(ra), .render_data(pc``n)
`define SH(n) .clk_sys(clk), .init_reset(rs), .request_valid(rv[1]), .request_ready(sy``n), .word_address(pa), .request_read(pr), .request_lanes(pl), \
	.request_data(pd), .response_valid(sv``n), .response_data(sq``n)
`define EE(n) .clk_sys(clk), .init_reset(rst), .game_reset(1'b0), .restore_active(1'b0), .request_valid(rv[2]), .request_ready(ey``n), .request_unlock(ul), \
	.request_read(pr), .word_address(pa[10:0]), .request_lanes(pl), .request_data(pd), .response_valid(ev``n), .response_data(eq``n), .unlocked(eu``n), \
	.write_accepted(ew``n), .load_we(lw), .load_address(la), .load_data(ld), .dump_address(da), .dump_data(ed``n)
thunderjaws_palette_ram      #(.SNAPSHOT_ENABLE(1)) pn(`PA(1)); thunderjaws_palette_ram_de10 #(.SNAPSHOT_ENABLE(1)) po(`PA(0));
thunderjaws_shared_ram       sn(`SH(1));                        thunderjaws_shared_ram_de10  so(`SH(0));
thunderjaws_eeprom           en(`EE(1));                        thunderjaws_eeprom_de10      eo(`EE(0));
reg p_read = 0;
always @(posedge clk) if (rv[0] && py0) p_read <= pr;
always @(negedge clk) if (on) begin
	`EQ({pi1, pf1, py1, pv1, sy1, sv1, ey1, ev1, eu1, ew1}, {pi0, pf0, py0, pv0, sy0, sv0, ey0, ev0, eu0, ew0}, "a handshake")
	if (pv0 && p_read) begin `EQ(pq1, pq0, "palette, CPU data") end
	`EQ(pc1, pc0, "palette, picture data") `EQ(sq1, sq0, "shared RAM") `EQ(eq1, eq0, "EEPROM, CPU data") `EQ(ed1, ed0, "EEPROM, dump data")
	if (ew0 && !lw && da == pa[10:0]) hits = hits + 1;
	rv = $random(s); pr = $random(s); ul = ($random(s) & 3) == 0; rs = ($random(s) & 63) == 0; pa = $random(s) & 15'h401f; pl = $random(s); pd = $random(s);
	ra = $random(s) & 11'h1f; la = $random(s) & 11'h1f; da = $random(s) & 11'h1f; ld = $random(s); lw = ($random(s) & 15) == 0;
end

// ---- gamma: pixels and table writes, many to the same place
reg ce = 0, de = 0, hb = 0, vb = 0, hs = 0, vs = 0; reg [23:0] px = 0; reg gw = 0, ge = 0, gr = 1; reg [9:0] ga = 0; reg [7:0] gv = 0; wire [21:0] b1, b0; wire [29:0] g1, g0;
assign b1[20:0] = {1'b0, ge, gw, ga, gv}, b0[20:0] = {1'b0, ge, gw, ga, gv};
`define GA(n) .clk_sys(clk), .init_reset(gr), .ce_in(ce), .de_in(de), .hb_in(hb), .vb_in(vb), .hs_in(hs), .vs_in(vs), .rgb_in(px), .gamma_bus(b``n), \
	.ce_out(g``n[0]), .de_out(g``n[1]), .hb_out(g``n[2]), .vb_out(g``n[3]), .hs_out(g``n[4]), .vs_out(g``n[5]), .rgb_out(g``n[29:6])
thunderjaws_gamma gn(`GA(1)); thunderjaws_gamma_de10 go(`GA(0));
always @(negedge clk) if (on) begin
	`EQ(g1, g0, "gamma")
	{de, hb, vb, hs, vs, ge} = $random(s) | 32; ce = ($random(s) & 1); px = $random(s) & 24'h070707; gw = $random(s); ga = $random(s) & 10'h307; gv = $random(s);
	gr = ($random(s) & 255) == 0;
end

// ---- dpram_hs: here the other port reads the new byte where the DE10 reads the old one; everything else alike
reg [4:0] aa = 0, ab = 0; reg wa = 0, wb = 0; reg [7:0] ea = 0, eb = 0; wire [7:0] qa1, qb1, qa0, qb0;
dpram_hs      #(.dWidth(8), .aWidth(5)) hn(.clk(clk), .addr_a(aa), .we_a(wa), .d_a(ea), .q_a(qa1), .addr_b(ab), .we_b(wb), .d_b(eb), .q_b(qb1));
dpram_hs_de10 #(.dWidth(8), .aWidth(5)) ho(.clk(clk), .addr_a(aa), .we_a(wa), .d_a(ea), .q_a(qa0), .addr_b(ab), .we_b(wb), .d_b(eb), .q_b(qb0));
reg ca = 0, cb = 0; reg [7:0] na = 0, nb = 0;
always @(posedge clk) begin ca <= wb && !wa && aa == ab; cb <= wa && !wb && aa == ab; na <= eb; nb <= ea; end
always @(negedge clk) if (on) begin
	`EQ(qa1, (ca ? na : qa0), "dpram_hs port a") `EQ(qb1, (cb ? nb : qb0), "dpram_hs port b")
	aa = $random(s); ab = $random(s); ea = $random(s); eb = $random(s); wa = ($random(s) & 3) == 0; wb = ($random(s) & 3) == 0 && !(wa && aa == ab);
end

// a backup word really used: the renderer sees another word than the CPU's
always @(posedge clk) if (on && vn.bank[0].word_bank.snapshot.storage.use_snapshot && (vn.bank[0].word_bank.snapshot.storage.saved_dirty)) saved <= saved + 1;
initial begin
	// registers without a value in the text start at 0 in the device, on both boards
	so.response_data = 0; go.corrected = 0;
	repeat (10) @(negedge clk); rst = 0; gr = 0;
	repeat (3) @(negedge clk);
	while (!(i0 && i1 && pi0 && pi1)) @(negedge clk);
	rv = 4'b0010; rs = 1; @(negedge clk); rs = 0; rv = 4'b0111; pr = 1; aa = 1; @(negedge clk); @(negedge clk); ce = 1; repeat (8) @(negedge clk);
	on = 1; repeat (300000) @(negedge clk);
	if (wrong == 0 && reads > 20000 && saved > 1000 && hits > 100) $display("PASS thunderjaws_ram: %0d CPU reads, %0d saved words shown, %0d dumps of a word being written", reads, saved, hits);
	else $display("FAIL thunderjaws_ram: %0d wrong (%0d reads, %0d saved, %0d hits)", wrong, reads, saved, hits);
	$finish;
end
endmodule
