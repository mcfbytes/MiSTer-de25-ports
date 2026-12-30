// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/heavyunit_sdram.sh: heavyunit_sdram with the DE25 form of its controller (n) on two strict chips, as the board has them, and its
// DE10 text (o) on lenient ones, the same requests for both. Commands and answers must be equal on every clock, and every word right.
`timescale 1ps/1ps
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
module heavyunit_sdram_tb;
// PH: the SDRAM clock's phase. R: clock out plus data in. CO: how much later than the clock pin the other pins change.
parameter integer SEED = 1, N = 60000, PH = 7000, R = 4200, CO = 0, M = 1<<22;   // M: how many words are used
localparam integer H = 10416;              // half of 20.833 ns
localparam integer EXTRA = 96;             // the DE10 text's start-up is so many clocks shorter
reg clk = 0, clk_n = 0, clk_o = 0;
initial forever begin #H clk = 1; #H clk = 0; end
initial begin #(H + PH); forever begin clk_n = 1; #H clk_n = 0; #H; end end
initial begin #(H + 6250); forever begin clk_o = 1; #H clk_o = 0; #H; end end

integer s = SEED, i, k, wrong = 0, diffs = 0, words = 0, wrote = 0, hits = 0, asked = 0, idle = 0, busy = 1;
reg rst_n = 1, rst_o = 1, on = 0, dl = 1;
reg cv = 0, ov = 0, of = 0, tv = 0, lv = 0; reg [24:0] ca = 0, oa = 0, ta = 0, la = 0; reg [15:0] ld = 0; reg [1:0] lb = 3;
reg [15:0] ref_ [0:(1<<22)-1];
`define SIDE(S) \
wire [15:0] dq_``S, do_``S, d2_``S, out_``S; wire [12:0] a_``S; wire [1:0] ba_``S; wire ml_``S, mh_``S, cs_``S, we_``S, ras_``S, cas_``S, cke_``S, oe_``S, o2_``S, dr_``S; \
wire ini_``S, dra_``S, cr_``S, cq_``S, or_``S, oq_``S, ol_``S, tr_``S, tq_``S, lr_``S, lq_``S; wire [7:0] cd_``S; wire [31:0] cl_``S; wire [63:0] od_``S, td_``S; \
assign dq_``S = dr_``S ? out_``S : oe_``S ? do_``S : o2_``S ? d2_``S : 16'hzzzz;
`define PORTS(S) .clk(clk), .reset(rst_``S), .download_active(dl), .initialized(ini_``S), .drained(dra_``S), \
	.cpu_req_valid(cv), .cpu_req_ready(cr_``S), .cpu_req_addr(ca), .cpu_rsp_valid(cq_``S), .cpu_rsp_data(cd_``S), .cpu_rsp_line_data(cl_``S), \
	.object_req_valid(ov), .object_req_full_tile(of), .object_req_ready(or_``S), .object_req_addr(oa), .object_rsp_valid(oq_``S), .object_rsp_last(ol_``S), .object_rsp_data(od_``S), \
	.tile_req_valid(tv), .tile_req_ready(tr_``S), .tile_req_addr(ta), .tile_rsp_valid(tq_``S), .tile_rsp_data(td_``S), \
	.load_req_valid(lv), .load_req_ready(lr_``S), .load_req_addr(la), .load_req_data(ld), .load_req_be(lb), .load_rsp_valid(lq_``S), \
	.dq_in(dq_``S), .dq_out(out_``S), .dq_oe(dr_``S), .sdram_addr(a_``S), .sdram_bank(ba_``S), .sdram_dqml(ml_``S), .sdram_dqmh(mh_``S), .sdram_ncs(cs_``S), \
	.sdram_nwe(we_``S), .sdram_nras(ras_``S), .sdram_ncas(cas_``S), .sdram_cke(cke_``S), .sdram_clk()
`SIDE(n)
`SIDE(o)
heavyunit_sdram      dut(`PORTS(n));
heavyunit_sdram_de10 old(`PORTS(o));
wire [20:0] pn; wire [15:0] dn; wire on_;
assign #(CO) pn = {cs_n, ras_n, cas_n, we_n, ba_n, a_n, mh_n, ml_n};
assign #(CO) dn = dq_n;
assign #(CO) on_ = dr_n;
`define CHIP(CK, P, D, OE) .clk_pin(CK), .cke(1'b1), .ras_n(P[19]), .cas_n(P[18]), .we_n(P[17]), .ba(P[16:15]), .a(P[14:2]), .dqm(P[1:0]), .dq_i(D), .dq_i_oe(OE)
heavyunit_sdram_model #(.DI(R)) chip_n(`CHIP(clk_n, pn, dn, on_), .cs_n(pn[20]), .dq_o(do_n), .dq_o_oe(oe_n));
heavyunit_sdram_model #(.DI(R)) chip2_n(`CHIP(clk_n, pn, dn, on_), .cs_n(~pn[20]), .dq_o(d2_n), .dq_o_oe(o2_n));
wire [20:0] po = {cs_o, ras_o, cas_o, we_o, ba_o, a_o, mh_o, ml_o};
heavyunit_sdram_model #(.STRICT(0), .DI(3000)) chip_o(`CHIP(clk_o, po, dq_o, dr_o), .cs_n(cs_o), .dq_o(do_o), .dq_o_oe(oe_o));
assign o2_o = 0; assign d2_o = 0;

task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong <= 8) $display("FAIL %0s at %0t", w, $time); end endtask
wire [20:0] pn_now = {cs_n, ras_n, cas_n, we_n, ba_n, a_n, mh_n, ml_n};
wire [31:0] cn = {pn_now, ini_n, dra_n, cr_n, cq_n, or_n, oq_n, ol_n, tr_n, tq_n, lr_n, lq_n}, co = {po, ini_o, dra_o, cr_o, cq_o, or_o, oq_o, ol_o, tr_o, tq_o, lr_o, lq_o};
always @(negedge clk) if (on && cn !== co) begin diffs = diffs + 1; if (diffs <= 4) $display("FAIL the two forms differ at %0t: %h %h", $time, cn, co); end
task word(input [21:0] at, input [15:0] n, input [15:0] o); begin
	words = words + 1; if (n !== ref_[at]) fail("a word, DE25"); if (o !== ref_[at]) fail("a word, DE10"); end endtask

// each client asks, holds until taken, waits for the answer, and rests now and then
reg cw = 0, ow = 0, tw = 0, lw = 0; reg [24:0] cat = 0, oat = 0, tat = 0, lat = 0; reg [15:0] ldt = 0; reg [1:0] lbt = 3; integer ob = 0;
wire [31:0] rnd_mask = 2 * M - 1;
always @(negedge clk) if (on) begin
	if (cq_n) begin cw = 0; for (k = 0; k < 2; k = k + 1) word({cat[22:2], 1'b0} + k, cl_n[16*k +: 16], cl_o[16*k +: 16]); if (cd_n !== cl_n[8*cat[1:0] +: 8]) fail("the CPU's byte"); end
	if (oq_n) begin for (k = 0; k < 4; k = k + 1) word(oat[22:1] + 4 * ob + k, od_n[16*k +: 16], od_o[16*k +: 16]); ob = ob + 1; if (ol_n) ow = 0; end
	if (tq_n) begin tw = 0; for (k = 0; k < 4; k = k + 1) word(tat[22:1] + k, td_n[16*k +: 16], td_o[16*k +: 16]); end
	if (lq_n) begin lw = 0; wrote = wrote + 1; end
	#1;
	if (!dl) begin
		if (!cw && !cv && ($random(s) & 7) < busy) begin cv = 1; ca = ($random(s) & 1) ? (ca + 1) & rnd_mask : $random(s) & rnd_mask; end
		if (!ow && !ov && ($random(s) & 3) < busy) begin ov = 1; of = ($random(s) & 7) != 0; oa = $random(s) & rnd_mask & (of ? ~127 : ~7); end
		if (!tw && !tv && ($random(s) & 15) < busy) begin tv = 1; ta = $random(s) & rnd_mask & ~7; end
	end else if (!lw && !lv && ($random(s) & 3) < busy) begin lv = 1; la = ($random(s) & 3) ? la + 2 : $random(s) & rnd_mask; la = la & rnd_mask; la[0] = 0; ld = $random(s); lb = ($random(s) & 3) ? 2'b11 : $random(s); end
end
always @(posedge clk) if (on) begin
	if (cv && cr_n) begin cv <= #2 0; cw = 1; cat = ca; asked = asked + 1; end
	if (ov && or_n) begin ov <= #2 0; ow = 1; oat = oa; ob = 0; asked = asked + 1; end
	if (tv && tr_n) begin tv <= #2 0; tw = 1; tat = ta; asked = asked + 1; end
	if (lv && lr_n) begin lv <= #2 0; lw = 1; if (lb[0]) ref_[la[22:1]][7:0] = ld[7:0]; if (lb[1]) ref_[la[22:1]][15:8] = ld[15:8]; asked = asked + 1; end
end
initial begin
	#1; for (i = 0; i < M; i = i + 1) begin ref_[i] = (i * 40503) ^ (i >> 5) ^ 16'h5a3c; chip_n.mem[i] = ref_[i]; chip_o.mem[i] = ref_[i]; end
	repeat (10) @(posedge clk); #1 rst_n = 0;
	repeat (EXTRA) @(posedge clk); #1 rst_o = 0;
	while (!(ini_n && ini_o)) @(posedge clk);
	repeat (4) @(posedge clk); #1 on = 1;
	for (i = 0; i < 6; i = i + 1) begin          // load, run, three times; the last run is as busy as the clients can be
		asked = 0; busy = (i == 5) ? 99 : 1; k = 0;
		while (asked < ((i & 1) ? N / 3 : N / 12) && idle < 4000) begin @(posedge clk); idle = idle + 1; if ((cv && cr_n) || (ov && or_n) || (tv && tr_n) || (lv && lr_n)) idle = 0; end
		if (idle >= 4000) begin fail("the controller stands still"); i = 6; end
		busy = 0; repeat (400) @(posedge clk);
		#3; if (!dra_n) fail("not drained"); cv = 0; ov = 0; tv = 0; lv = 0; dl = ~dl; repeat (4) @(posedge clk);
	end
	repeat (3000) @(negedge clk);             // refresh alone
	for (i = 0; i < M; i = i + 1) if (chip_n.mem[i] !== ref_[i]) fail("a word in the chip at the end");
	if (chip2_n.reads + chip2_n.writes != 0) fail("a READ or WRITE to the second chip");
	if (!chip2_n.ready || chip2_n.refreshes < chip_n.refreshes - 1) fail("the second chip's start or refresh");
	$display("phase %0d ps, clock out + data in %0d ps, command skew %0d ps: %0d words read, %0d written, %0d refreshes, longest gap %0d ns",
		PH, R, CO, words, wrote, chip_n.refreshes, chip_n.worst_ref / 1000);
	if (wrong + diffs + chip_n.errors + chip2_n.errors == 0 && words > N && wrote > N/8 && chip_n.refreshes > 20) $display("PASS heavyunit_sdram");
	else $display("FAIL heavyunit_sdram: %0d wrong, %0d clocks differ, %0d chip errors", wrong, diffs, chip_n.errors + chip2_n.errors);
	$finish;
end
endmodule
