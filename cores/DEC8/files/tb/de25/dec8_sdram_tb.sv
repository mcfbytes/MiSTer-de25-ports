// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/dec8_sdram.sh: d8_sdram with its DE25 form (n) on a strict chip and its DE10 text (o) on a lenient one, the same requests for
// both. Commands and answers must be equal on every clock, and every byte right.
`timescale 1ps/1ps
module dec8_sdram_tb;
// PH: the SDRAM clock's phase. R: clock out plus data in. CO: how much later than the clock pin the other pins change.
localparam integer H = 10416;              // half of 20.833 ns
localparam integer EXTRA = 42;             // the DE10 text's start-up is so many clocks shorter: six refreshes
parameter integer R = 4200, CO = 0;
int SEED = 1, N = 60000, PH = 7000;
localparam integer PW = 1 << 18, GW = 1 << 18;   // words of program and of graphics in use
reg clk = 0, clk_n = 0;
initial forever begin #H clk = 1; #H clk = 0; end
initial begin #1; #(H + PH - 1); forever begin clk_n = 1; #H clk_n = 0; #H; end end
wire clk_o = ~clk;

int wrong = 0, diffs = 0, bytes = 0, words = 0, wrote = 0, asked = 0, idle = 0, busy = 1, rnd;
reg rst_n = 0, rst_o = 0, on = 0, run = 0;
reg cq = 0, sq = 0, gq = 0, dw = 0; reg [19:0] ca = 0, sa = 0; reg [21:0] ga = 0; reg [23:0] da = 0; reg [7:0] dd = 0;
reg [15:0] prog [0:PW-1], gfx [0:GW-1];
`define SIDE(S) \
wire [15:0] dq_``S, do_``S; wire [12:0] a_``S; wire [1:0] ba_``S; wire ml_``S, mh_``S, cs_``S, we_``S, ras_``S, cas_``S, cke_``S, oe_``S; \
wire rd_``S, bz_``S, ck_``S, sk_``S, gg_``S, gv_``S; wire [7:0] cd_``S, sd_``S; wire [31:0] gd_``S;
`define PORTS(S, RST) .clk(clk), .i_capture_clk(clk), .rst_n(RST), .o_ready(rd_``S), .i_dl_wr(dw), .i_dl_addr(da), .i_dl_data(dd), .o_dl_busy(bz_``S), .i_cpu_run(run), \
	.i_cpu_req(cq), .i_cpu_addr(ca), .o_cpu_data(cd_``S), .o_cpu_ok(ck_``S), .i_sub_req(sq), .i_sub_addr(sa), .o_sub_data(sd_``S), .o_sub_ok(sk_``S), \
	.i_gfx_req(gq), .i_gfx_addr(ga), .o_gfx_gnt(gg_``S), .o_gfx_rv(gv_``S), .o_gfx_data(gd_``S), .o_dbg_refreshes(), .o_dbg_ref_forced(), .o_dbg_cpu_maxlat(), \
	.o_dbg_sub_maxlat(), .o_dbg_dl_words(), .SDRAM_A(a_``S), .SDRAM_BA(ba_``S), .SDRAM_DQ(dq_``S), .SDRAM_DQML(ml_``S), .SDRAM_DQMH(mh_``S), .SDRAM_nCS(cs_``S), \
	.SDRAM_nRAS(ras_``S), .SDRAM_nCAS(cas_``S), .SDRAM_nWE(we_``S), .SDRAM_CKE(cke_``S)
`SIDE(n)
`SIDE(o)
d8_sdram      dut(`PORTS(n, rst_n));
d8_sdram_de10 old(`PORTS(o, rst_o));
wire dr_n = dut.dq_oe_io[0], dr_o = old.dq_oe_io[0];
assign dq_n = (oe_n && !dr_n) ? do_n : 16'hzzzz;
assign dq_o = (oe_o && !dr_o) ? do_o : 16'hzzzz;
wire [20:0] pn; wire [15:0] dn; wire on_;
assign #(CO) pn = {cs_n, ras_n, cas_n, we_n, ba_n, a_n, mh_n, ml_n};
assign #(CO) dn = dut.dq_out;
assign #(CO) on_ = dr_n;
`define CHIP(CK, P, D, OE) .clk_pin(CK), .cke(1'b1), .cs_n(P[20]), .ras_n(P[19]), .cas_n(P[18]), .we_n(P[17]), .ba(P[16:15]), .a(P[14:2]), .dqm(P[1:0]), .dq_i(D), .dq_i_oe(OE)
dec8_sdram_model #(.DI(R)) chip_n(`CHIP(clk_n, pn, dn, on_), .dq_o(do_n), .dq_o_oe(oe_n));
wire [20:0] po = {cs_o, ras_o, cas_o, we_o, ba_o, a_o, mh_o, ml_o};
dec8_sdram_model #(.STRICT(0), .DI(3000)) chip_o(`CHIP(clk_o, po, dq_o, dr_o), .dq_o(do_o), .dq_o_oe(oe_o));

task automatic fail(input string w); wrong++; if (wrong <= 8) $display("FAIL %s at %0t", w, $time); endtask
wire [27:0] cn = {cs_n, ras_n, cas_n, we_n, ba_n, a_n, dr_n, rd_n, bz_n, ck_n, sk_n, gg_n, gv_n, mh_n, ml_n}, co = {cs_o, ras_o, cas_o, we_o, ba_o, a_o, dr_o, rd_o, bz_o, ck_o, sk_o, gg_o, gv_o, mh_o, ml_o};
reg [21:0] want [$];
function automatic [7:0] pb(input [19:0] a); pb = a[0] ? prog[a[18:1]][7:0] : prog[a[18:1]][15:8]; endfunction
function automatic int rn(input int m); rn = int'($unsigned($urandom) % m); endfunction
always @(posedge clk) if (on) begin
	automatic reg [21:0] g;
	if (cn !== co) begin diffs++; if (diffs <= 4) $display("FAIL the two forms differ at %0t: %h %h", $time, cn, co); end
	if (gv_n) begin
		if (want.size() == 0) fail("graphics nobody asked for"); else begin
			g = want.pop_front(); words += 2;
			if (gd_n !== {gfx[g[18:1]], gfx[g[18:1] ^ 1]}) fail("graphics, DE25"); if (gd_o !== gd_n) fail("graphics, the two forms"); end end
	if (cq && ck_n) begin bytes++; if (cd_n !== pb(ca)) fail("the main CPU's byte, DE25"); if (cd_o !== cd_n) fail("the main CPU's byte, the two forms"); end
	if (sq && sk_n) begin bytes++; if (sd_n !== pb(sa)) fail("the sub CPU's byte, DE25"); if (sd_o !== sd_n) fail("the sub CPU's byte, the two forms"); end
	if (gq && gg_n) begin want.push_back(ga); asked++; end
	if ((cq && ck_n) || (sq && sk_n)) asked++;
	// the next requests: each held until it is answered
	if (cq && ck_n) cq <= #2 0; else if (!cq && run && rn(8) < busy) begin cq <= #2 1; ca <= #2 rn(4) != 0 ? 20'((ca + 1) % (2 * PW)) : 20'(rn(2 * PW)); end
	if (sq && sk_n) sq <= #2 0; else if (!sq && run && rn(8) < busy) begin sq <= #2 1; sa <= #2 rn(4) != 0 ? 20'((sa + 1) % (2 * PW)) : 20'(rn(2 * PW)); end
	if (gq && gg_n || !gq) begin gq <= #2 run && rn(4) < busy; ga <= #2 22'(rn(GW / 2) * 4); end
end
task automatic put(input [23:0] a, input [7:0] v);       // a byte of the download, as hps_io gives it: a strobe, then a look at BUSY
	while (bz_n) @(posedge clk);
	#2 dw = 1; da = a; dd = v; @(posedge clk); #2 dw = 0; repeat (6) @(posedge clk);
endtask
initial begin int w; reg [15:0] v; reg g;
	void'($value$plusargs("seed=%d", SEED)); void'($value$plusargs("n=%d", N)); void'($value$plusargs("ph=%d", PH));
	void'($urandom(SEED));
	#2; for (int i = 0; i < PW; i++) begin prog[i] = 16'((i * 40503) ^ (i >> 5) ^ 16'h5a3c); chip_n.mem[i] = prog[i]; chip_o.mem[i] = prog[i]; chip_n.mem[i + (3 << 20)] = prog[i]; chip_o.mem[i + (3 << 20)] = prog[i]; end
	for (int i = 0; i < GW; i++) begin gfx[i] = 16'((i * 30011) ^ (i >> 7) ^ 16'hc35a); for (int b = 1; b < 3; b++) begin chip_n.mem[i + (b << 20)] = gfx[i]; chip_o.mem[i + (b << 20)] = gfx[i]; end end
	repeat (10) @(posedge clk); #2 rst_n = 1;
	repeat (EXTRA) @(posedge clk); #2 rst_o = 1;
	while (!(rd_n && rd_o)) @(posedge clk);
	repeat (4) @(posedge clk); #2 on = 1;
	for (int k = 0; k < 3; k++) begin                       // load, run, three times; the last run is as busy as the clients can be
		g = 0; w = 0;
		for (int i = 0; i < N / 60; i++) begin
			if (i % 50 == 0) begin g = ~g; w = rn(PW); end else w = (w + 1) % PW;
			v = 16'($urandom); put(g ? 24'(24'h100000 + 2 * w) : 24'(2 * w), v[15:8]); put(g ? 24'(24'h100001 + 2 * w) : 24'(2 * w + 1), v[7:0]);
			if (g) gfx[w] = v; else prog[w] = v;
			wrote++;
		end
		while (bz_n) @(posedge clk);
		repeat (1200) @(posedge clk); #2 run = 1; asked = 0; idle = 0; busy = k == 2 ? 99 : 1;
		while (asked < N / 3 && idle < 4000) begin @(posedge clk); idle++; if ((cq && ck_n) || (sq && sk_n) || (gq && gg_n)) idle = 0; end
		if (idle >= 4000) begin fail("the controller stands still"); break; end
		busy = 0; repeat (400) @(posedge clk);
		if (want.size() != 0 || cq || sq) fail("a request without its answer");
		#2 run = 0; gq = 0; repeat (20) @(posedge clk);
	end
	repeat (6000) @(posedge clk);             // refresh alone
	for (int i = 0; i < PW; i++) if (chip_n.mem[i] !== prog[i] || chip_n.mem[i + (3 << 20)] !== prog[i]) fail("a word of the program in the chip");
	for (int i = 0; i < GW; i++) if (chip_n.mem[i + (1 << 20)] !== gfx[i] || chip_n.mem[i + (2 << 20)] !== gfx[i]) fail("a word of the graphics in the chip");
	$display("phase %0d ps, clock out + data in %0d ps, command skew %0d ps: %0d CPU bytes, %0d words of graphics, %0d words loaded, %0d refreshes, longest gap %0d ns",
		PH, R, CO, bytes, words, wrote, chip_n.refreshes, chip_n.worst_ref / 1000);
	if (wrong + diffs + chip_n.errors == 0 && bytes > N / 4 && words > N / 4 && wrote >= 3 * (N / 60) && chip_n.refreshes > 20) $display("PASS dec8_sdram");
	else $display("FAIL dec8_sdram: %0d wrong, %0d clocks differ, %0d chip errors", wrong, diffs, chip_n.errors);
	$finish;
end
endmodule
