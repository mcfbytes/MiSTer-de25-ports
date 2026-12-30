// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/suna8_sdram.sh: suna8_media_sdram's DE25 form (n) on the strict chip and its DE10 text (o) on a lenient one,
// the same clocks and requests for both. Every output and every command must be equal on every clock.
`timescale 1ps/1ps
module suna8_sdram_tb;
parameter integer SEED = 1, N = 200000, PH = 14000, R = 6000, IMG = 4096;
localparam integer H = 20834;              // half of 41.667 ns, rounded up: 4800 clocks are to be 200 us

reg clk = 0, clk_s = 0;
initial forever begin #H clk = 1; #H clk = 0; end
initial begin #(H + PH); forever begin clk_s = 1; #H clk_s = 0; #H; end end

integer s = SEED, i, r, wrong = 0, diffs = 0, served = 0, waits = 0;
reg         rst_n_ = 1, rst_o_ = 1, run = 0, dl = 0, ver = 0, wv = 0;
reg  [31:0] crc;
reg  [24:0] wa = 0;
reg   [7:0] wd = 0;
reg  [19:0] a0 = 0, a3 = 0, a4 = 0;
reg  [15:0] a1 = 0, a2 = 0, a5 = 0;
reg   [7:0] a6 = 0;
reg   [2:0] rq = 0;

// what byte lies at an address: the image below IMG comes through the loader, the rest straight into the chips
function [15:0] word(input [20:0] w); word = (w * 21'd40503) ^ (w >> 5) ^ 16'h5a3c; endfunction
function [7:0] by(input [24:0] a); reg [15:0] t; begin t = word(a[21:1]); by = a[0] ? t[15:8] : t[7:0]; end endfunction
function [63:0] line(input [24:0] a); line = {word({a[21:3], 2'd3}), word({a[21:3], 2'd2}), word({a[21:3], 2'd1}), word({a[21:3], 2'd0})}; endfunction
function [24:0] abs(input integer c); case (c)
	0: abs = a0; 1: abs = 25'h080000 + a1; 2: abs = 25'h090000 + a2; 3: abs = 25'h0a0000 + a3;
	4: abs = 25'h1a0000 + a4; 5: abs = 25'h2a0000 + a5; default: abs = 25'h2b0000 + a6;
endcase endfunction

`define SIDE(S) \
wire [15:0] dq_``S, do_``S; wire [12:0] a_``S; wire [1:0] ba_``S; \
wire cs_``S, we_``S, ras_``S, cas_``S, cke_``S, ck_``S, oe_``S, ml_``S, mh_``S; \
wire mr_``S, mi_``S, va_``S, vf_``S, bd_``S, mb_``S, ta_``S, iw_``S, wb_``S; \
wire [31:0] vc_``S; wire [6:0] cm_``S, rdy_``S; wire [55:0] q_``S; wire [127:0] ln_``S;
`define PORTS(S) .clk(clk), .runtime_enable(run), .download_active(dl), .verify_enable(ver), .verify_size(IMG[24:0]), \
	.verify_expected_crc(crc), .media_ready(mr_``S), .media_initialized(mi_``S), .media_verify_active(va_``S), \
	.media_verify_failed(vf_``S), .media_bytes_dropped(bd_``S), .media_verify_crc(vc_``S), .media_busy(mb_``S), \
	.debug_cache_miss(cm_``S), .debug_transaction_active(ta_``S), .media_wr_valid(wv), .media_wr_addr(wa), .media_wr_data(wd), \
	.ioctl_wait(iw_``S), .media_write_busy(wb_``S), \
	.main_addr(a0), .main_req(rq[0]), .main_q(q_``S[7:0]), .main_ready(rdy_``S[0]), \
	.sound_addr(a1), .sound_req(rq[1]), .sound_q(q_``S[15:8]), .sound_ready(rdy_``S[1]), \
	.pcm_addr(a2), .pcm_req(rq[2]), .pcm_q(q_``S[23:16]), .pcm_ready(rdy_``S[2]), \
	.gfx1_addr(a3), .gfx1_q(q_``S[31:24]), .gfx1_line_q(ln_``S[63:0]), .gfx1_ready(rdy_``S[3]), \
	.gfx2_addr(a4), .gfx2_q(q_``S[39:32]), .gfx2_line_q(ln_``S[127:64]), .gfx2_ready(rdy_``S[4]), \
	.sample_addr(a5), .sample_q(q_``S[47:40]), .sample_ready(rdy_``S[5]), \
	.prom_addr(a6), .prom_q(q_``S[55:48]), .prom_ready(rdy_``S[6]), \
	.SDRAM_DQ(dq_``S), .SDRAM_A(a_``S), .SDRAM_BA(ba_``S), .SDRAM_CLK(ck_``S), .SDRAM_CKE(cke_``S), .SDRAM_DQML(ml_``S), \
	.SDRAM_DQMH(mh_``S), .SDRAM_nWE(we_``S), .SDRAM_nCAS(cas_``S), .SDRAM_nRAS(ras_``S), .SDRAM_nCS(cs_``S)
`define CHIP(S) .clk_pin(ck_``S), .cke(cke_``S), .cs_n(cs_``S), .ras_n(ras_``S), .cas_n(cas_``S), .we_n(we_``S), .ba(ba_``S), \
	.a(a_``S), .dqm({mh_``S, ml_``S}), .dq_i(dq_``S), .dq_o(do_``S), .dq_o_oe(oe_``S)
`SIDE(n)
`SIDE(o)
assign dq_n = oe_n ? do_n : 16'hzzzz;
assign (pull1, pull0) dq_o = oe_o ? do_o : 16'hzzzz;   // the held word is weak: a write of the controller wins
suna8_media_sdram      dut(.clk_sdram(clk_s), .reset(~rst_n_), `PORTS(n));
suna8_media_sdram_de10 old(.reset(~rst_o_), `PORTS(o));
suna8_sdram_model #(.DI(R))                             chip_n(`CHIP(n), .dq_i_oe(dut.u_controller.dq_oe));
suna8_sdram_model #(.STRICT(0), .KEEP(1), .DI(3000))    chip_o(`CHIP(o), .dq_i_oe(old.u_controller.dq_oe));

task fail(input [8*40:1] what); begin
	wrong = wrong + 1; if (wrong <= 12) $display("FAIL %0s at %0t", what, $time);
end endtask

// lockstep, from the end of both start-ups (the DE25 side leaves reset 18 clocks early for its six refreshes more)
reg lock = 0;
integer c;
wire [255:0] on = {mr_n, mi_n, va_n, vf_n, bd_n, mb_n, ta_n, iw_n, wb_n, vc_n, cm_n, rdy_n, cs_n, ras_n, cas_n, we_n, ba_n, a_n};
wire [255:0] oo = {mr_o, mi_o, va_o, vf_o, bd_o, mb_o, ta_o, iw_o, wb_o, vc_o, cm_o, rdy_o, cs_o, ras_o, cas_o, we_o, ba_o, a_o};
always @(negedge clk) if (lock) begin
	if (on !== oo) begin diffs = diffs + 1; if (diffs <= 4) $display("FAIL the two forms differ at %0t: %h %h", $time, on, oo); end
	if (run) begin
		for (c = 0; c < 7; c = c + 1) if (rdy_n[c]) begin
			served = served + 1;
			if (q_n[c*8 +: 8] !== by(abs(c))) fail("a byte, DE25");
			if (q_o[c*8 +: 8] !== by(abs(c))) fail("a byte, DE10");
		end
		if (rdy_n[3] && ln_n[63:0] !== line(abs(3))) fail("a gfx1 line, DE25");
		if (rdy_n[4] && ln_n[127:64] !== line(abs(4))) fail("a gfx2 line, DE25");
	end
end

task load(input integer bad); integer k, b, late; begin
	crc = 32'hffffffff;
	for (k = 0; k < IMG; k = k + 1) begin
		crc = crc ^ by(k); for (b = 0; b < 8; b = b + 1) crc = crc[0] ? (crc >> 1) ^ 32'hedb88320 : crc >> 1;
	end
	crc = ~crc;
	@(posedge clk) dl <= 1; repeat (4) @(posedge clk);
	k = 0; late = 0;
	while (k < IMG) begin     // three bytes in four clocks, and up to 40 clocks more after the wait has risen
		@(posedge clk);
		if (iw_n) begin late = late + 1; waits = waits + 1; end else late = 0;
		if (late < 40 && ($random(s) & 3) != 0) begin wv <= 1; wa <= k; wd <= by(k) ^ (k == bad); k = k + 1; end
		else wv <= 0;
	end
	@(posedge clk) wv <= 0; @(posedge clk);
	while (wb_n || wb_o) @(posedge clk);
	dl <= 0; @(posedge clk) ver <= 1;
	repeat (8) @(posedge clk);
	k = 0; while ((va_n || va_o) && k < IMG * 8) begin @(posedge clk); k = k + 1; end
	repeat (4) @(posedge clk);
	ver <= 0;
	if (bad < 0) begin if (!mr_n || vf_n || bd_n) fail("the image check, DE25"); if (!mr_o) fail("the image check, DE10"); end
	else if (mr_n || !vf_n) fail("a wrong byte was not seen");
end endtask

initial begin
	#1;
	for (i = 0; i < (1<<21); i = i + 1) begin chip_n.mem[i] = (i < IMG/2) ? 16'h0 : word(i); chip_o.mem[i] = (i < IMG/2) ? 16'h0 : word(i); end
	rst_n_ = 0; rst_o_ = 0;
	repeat (10) @(posedge clk);
	#1 rst_n_ = 1; repeat (18) @(posedge clk);
	#1 rst_o_ = 1;
	while (!(mi_n && mi_o)) @(posedge clk);
	lock = 1;
	load(77); load(-1);
	run <= 1;
	for (r = 0; r < N; r = r + 1) begin
		@(posedge clk);
		rq <= ~($random(s) & $random(s));
		if (rdy_n[0] && ($random(s) & 3) == 0) a0 <= ($random(s) & 7) ? (a0 + 1) & 20'h7ffff : $random(s) & 20'h7ffff;
		if (rdy_n[1] && ($random(s) & 7) == 0) a1 <= ($random(s) & 7) ? a1 + 1 : $random(s);
		if (rdy_n[2] && ($random(s) & 63) == 0) a2 <= ($random(s) & 7) ? a2 + 1 : $random(s);
		if (rdy_n[3] && ($random(s) & 1) == 0) a3 <= ($random(s) & 3) ? a3 ^ 20'h80000 : $random(s);
		if (rdy_n[4] && ($random(s) & 1) == 0) a4 <= ($random(s) & 3) ? a4 + 8 : $random(s);
		if (rdy_n[5] && ($random(s) & 63) == 0) a5 <= $random(s);
		if (rdy_n[6] && ($random(s) & 63) == 0) a6 <= $random(s);
	end
	run <= 0; repeat (1000) @(posedge clk);      // refresh alone
	$display("phase %0d ps, return %0d ps: %0d reads, %0d writes, %0d refreshes, longest gap %0d ns, %0d served, %0d waits",
		PH, R, chip_n.reads, chip_n.writes, chip_n.refreshes, chip_n.worst_ref / 1000, served, waits);
	if (wrong + diffs + chip_n.errors == 0 && served > N && chip_n.reads > 800 && waits > 0 && chip_n.refreshes > 50) $display("PASS suna8_sdram");
	else $display("FAIL suna8_sdram: %0d wrong, %0d clocks differ, %0d chip errors", wrong, diffs, chip_n.errors);
	$finish;
end
endmodule
