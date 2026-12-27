// SPDX-License-Identifier: GPL-3.0-or-later
// The parts of the TSConf core that MISTER_DE25 writes in another form, each beside upstream's text (modules with _up, cut out
// of the base revision by tsconf_units.sh) under the same random inputs. usage: tb/de25/tsconf_units.sh
`timescale 1ps/1ps
// Intel's scfifo as keyboard.v uses it: no show-ahead; `LAT` clocks from rdreq to q
module scfifo #(parameter lpm_width = 8, lpm_widthu = 8, lpm_numwords = 256, lpm_showahead = "OFF", overflow_checking = "ON",
	underflow_checking = "ON", add_ram_output_register = "OFF") (
	input clock, input [lpm_width-1:0] data, input wrreq, rdreq, sclr, output [lpm_width-1:0] q, output empty);
parameter integer LAT = `FIFO_LAT;
reg [lpm_width-1:0] m [0:lpm_numwords-1], q1 = 0, q2 = 0;
integer w = 0, r = 0, vis = 0;
assign q = LAT == 1 ? q1 : q2;
assign empty = vis == r;
always @(posedge clock) begin
	q2 <= q1; vis <= w;
	if (wrreq && w - r < lpm_numwords) begin m[w % lpm_numwords] <= data; w <= w + 1; end
	if (rdreq && vis != r) begin q1 <= m[r % lpm_numwords]; r <= r + 1; end
	if (sclr) begin w <= 0; r <= 0; vis <= 0; end
end
endmodule

module tsconf_units_tb;
localparam integer T = 11904;
integer bad = 0, seed = 7;
task automatic fail(input string s); begin bad = bad + 1; if (bad <= 12) $display("FAIL %s at %0t", s, $time); end endtask
function automatic [31:0] rnd(input integer m); rnd = ($unsigned($random(seed)) >> 8) % m;   /* the low bits of $random repeat */ endfunction

// ---- the clocks: SKEW makes fclk late at the registers. Early is a hold matter, for the timing analyser
parameter integer SKEW = 0;
reg ck = 0, fclk = 0, f0 = 0; integer nc = 0;
always #(T/2) begin ck = ~ck; if (ck) begin nc = nc + 1; if (nc % 3 == 0) f0 = 1; if (nc % 3 == 1) f0 = 0; end end
always @(f0) fclk <= #(1000 + SKEW) f0;
wire clk_sys; assign #1000 clk_sys = ck;
`include "tsconf_ce.vh"
// upstream: a divider on the falling edge opens the clock gate for one pulse in three
reg t_ce; integer nce = 0;
always @(posedge clk_sys) begin
	t_ce = ce_28m;                           // what a clk_sys register sees at this edge
	#(T/4) if (nc > 12) begin
		if (t_ce !== fclk) fail("ce_28m is not at fclk's rising edge");   // fclk is high for the third of its period after its edge
		if (t_ce) nce = nce + 1;
	end
end

// ---- the tile and sprite renderer, reset by a comparator of fclk registers
reg clk = 0; always #(T) clk = ~clk;
integer t = 0; always @(posedge clk) #(T/8) t = t + 1;   // before all who read it: blocks that wait equally long take turns
reg rst = 1; reg [8:0] x = 0, line = 0; reg [2:0] xs = 0; reg xf = 0, go = 0, pn = 0, nx = 0; reg [5:0] ad = 0; reg [7:0] pg = 0;
reg [3:0] pal = 0; reg [15:0] rd = 0;
wire a_rdy, b_rdy, a_we, b_we, a_rq, b_rq; wire [8:0] a_wa, b_wa; wire [7:0] a_wd, b_wd; wire [20:0] a_da, b_da;
video_ts_render dut_r(clk, rst, x, xs, xf, go, ad, line, pg, pal, a_rdy, a_wa, a_wd, a_we, a_da, a_rq, rd, pn, nx);
video_ts_render_up ref_r(clk, rst, x, xs, xf, go, ad, line, pg, pal, b_rdy, b_wa, b_wd, b_we, b_da, b_rq, rd, pn, nx);
integer nwe = 0, nrs = 0;
always @(posedge clk) begin
	#(T/4);
	rst = t < 4 || rnd(60) == 0; go = rnd(5) == 0; pn = rnd(3) == 0; nx = rnd(3) == 0;
	x = rnd(512); xs = rnd(8); xf = rnd(2); ad = rnd(64); line = rnd(512); pg = rnd(256); pal = rnd(16); rd = rnd(65536);
	#(T/4) if (t > 40) begin
		if ({a_rdy, a_we, a_rq, a_da} !== {b_rdy, b_we, b_rq, b_da} || (b_we && {a_wa, a_wd} !== {b_wa, b_wd})) fail("video_ts_render differs");
		if (b_we) nwe = nwe + 1; if (rst) nrs = nrs + 1;
	end
end

// ---- the interrupts
reg zp = 0, res = 1, wn = 1, sf = 0, sl = 0, sd = 0, sw = 0, vd = 0, ia = 0; reg [7:0] im = 8'hff;
wire [7:0] a_v, b_v; wire a_n, b_n;
zint dut_i(.clk(clk), .zpos(zp), .res(res), .wait_n(wn), .int_start_frm(sf), .int_start_lin(sl), .int_start_dma(sd), .int_start_wtp(sw),
	.vdos(vd), .intack(ia), .intmask(im), .im2vect(a_v), .int_n(a_n));
zint_up ref_i(.clk(clk), .zpos(zp), .res(res), .wait_n(wn), .int_start_frm(sf), .int_start_lin(sl), .int_start_dma(sd), .int_start_wtp(sw),
	.vdos(vd), .intack(ia), .intmask(im), .im2vect(b_v), .int_n(b_n));
integer nin = 0, nend = 0; reg on = 1;
always @(posedge clk) begin
	#(T/4);
	res = t < 4; zp = rnd(4) == 0; wn = rnd(8) != 0; sf = t % 700 == 5; sl = rnd(90) == 0; sd = rnd(200) == 0; sw = rnd(300) == 0;
	vd = t % 5000 > 4800; ia = rnd(t % 20000 < 10000 ? 40 : 2000) == 0;   // in the second half the counter ends most interrupts
	 if (rnd(400) == 0) im = rnd(2) ? 1 : rnd(256) | 1;
	#(T/4) if (t > 800) begin
		if ({a_n, a_v} !== {b_n, b_v}) fail("zint differs");
		if (on && !b_n) nin = nin + 1; if (ref_i.int_frm && ref_i.intctr_fin && !b_n) nend = nend + 1; on = b_n;   // nend: ended by the counter
	end
end

// ---- the keyboard: the bytes handed over must be the same ones, in order, whichever clock they come in
reg [10:0] ps2 = 0; reg clr = 0; reg aa = 0, ba = 0; wire [7:0] a_sc, b_sc;
keyboard dut_k(.clk(clk), .reset(1'b0), .a(8'hff), .keyb(), .key_reset(), .scancode(a_sc), .scancode_ack(aa), .scancode_clr(clr),
	.matrix_update(1'b0), .ps2_key(ps2), .cfg_joystick1(3'd0), .cfg_joystick2(3'd0), .joystick1(8'd0), .joystick2(8'd0));
keyboard_up ref_k(.clk(clk), .reset(1'b0), .a(8'hff), .keyb(), .key_reset(), .scancode(b_sc), .scancode_ack(ba), .scancode_clr(clr),
	.matrix_update(1'b0), .ps2_key(ps2), .cfg_joystick1(3'd0), .cfg_joystick2(3'd0), .joystick1(8'd0), .joystick2(8'd0));
reg [7:0] ka [0:65535], kb [0:65535]; integer na = 0, nb = 0, wa = 0, wb = 0, i;
always @(posedge clk) begin                  // mc146818a.v acks long after the byte is up; so does this
	#(T/4);
	if (t % (t % 4000 < 400 ? 8 : 50) == 0 && rnd(3) == 0) ps2 = {~ps2[10], 1'(rnd(2)), 1'(rnd(2)), 8'(1 + rnd(126))};
	wa = a_sc != 0 && !aa ? wa + 1 : 0; aa = wa > 12; if (aa) begin ka[na] = a_sc; na = na + 1; wa = 0; end
	wb = b_sc != 0 && !ba ? wb + 1 : 0; ba = wb > 12; if (ba) begin kb[nb] = b_sc; nb = nb + 1; wb = 0; end
end

// ---- ZiFi's FIFO, show-ahead, against a queue
reg wr = 0, rq = 0, sc = 0; reg [7:0] d = 0; wire [7:0] q; wire em, fu; wire [7:0] us;
snes_fifo_a5 #(.WIDTH(8), .WIDTHU(8)) dut_f(.clock(clk), .aclr(1'b0), .data(d), .wrreq(wr), .rdreq(rq), .sclr(sc), .q(q), .empty(em),
	.full(fu), .usedw(us));
reg [7:0] fq [$]; integer nf = 0;
always @(posedge clk) begin
	if (rq && !em) begin nf = nf + 1; if (fq.size() == 0) fail("the FIFO has a word too many"); else if (q !== fq.pop_front()) fail("the FIFO's word"); end
	if (wr && !fu) fq.push_back(d);
	if (sc) fq.delete();
	#(T/4);
	if (us !== (fq.size() & 255)) fail("the FIFO's level");
	wr = rnd(16) < (t % 4000 < 2000 ? 11 : 4); rq = rnd(16) < 7; sc = rnd(3000) == 0; d = rnd(256);
end

// ---- the RAM, one writer: a word read in the clock it is written is the old one
reg [7:0] ra = 0, rb = 0; reg [15:0] rdt = 0; reg rw = 0; wire [15:0] rq1; reg [15:0] rm [0:255], ex = 0; reg v = 0; integer nh = 0;
dpram #(.DATAWIDTH(16), .ADDRWIDTH(8)) dut_m(.clock(clk), .address_a(ra), .data_a(rdt), .wren_a(rw), .q_a(), .address_b(rb), .q_b(rq1));
initial for (i = 0; i < 256; i = i + 1) rm[i] = 0;
always @(posedge clk) begin
	if (v && rq1 !== ex) fail("the RAM's word");
	ex = rm[rb]; v = 1; if (rw && ra == rb) nh = nh + 1; if (rw) rm[ra] = rdt;
	#(T/4) ra = rnd(256); rb = rnd(3) == 0 ? ra : rnd(256); rdt = rnd(65536); rw = rnd(2);
end

initial begin
	wait (t == 200000);
	for (i = 0; i < 1000 && i < na && i < nb; i = i + 1) if (ka[i] !== kb[i]) begin fail($sformatf("scancode %0d: %h, upstream %h", i, ka[i], kb[i])); i = 1000; end
	if (nce < 1000 || nwe < 1000 || nrs < 1000 || nin < 100 || nend < 20 || na < 1000 || nb < 1000 || nf < 10000 || nh < 1000) fail("too little was tested");
	$display("%s: %0d ce, %0d pixels, %0d resets, %0d interrupts, %0d ended by the counter, %0d scancodes, %0d FIFO words, %0d collisions, %0d bad",
		bad ? "FAIL" : "PASS", nce, nwe, nrs, nin, nend, na, nf, nh, bad);
	$finish;
end
endmodule
