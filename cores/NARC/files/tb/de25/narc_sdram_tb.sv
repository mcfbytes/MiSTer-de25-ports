// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/narc_sdram.sh: rtl/mem/sdram.sv in its DE25 form (n) on the strict chip and as its DE10 text (o) on a lenient one,
// five ports asking at random from a clock a quarter as fast, as the core does. Every answer must come on the same clock and be right.
`timescale 1ps/1ps
module narc_sdram_tb;
// QUICK: the wait after power-up cut short. PH: SDRAM_CLK's phase. R: clock out plus data in. CO: how much later than the clock pin the other pins change.
parameter integer SEED = 1, N = 40000, PH = 5174, R = 3000, CO = 0, BUSY = 0, OH = 1800, QUICK = 0;
localparam integer H = 5174;
reg clk = 0, clk_n = 0, clk_o = 0, cs = 0;
initial forever begin #H clk = 1; #H clk = 0; end
initial begin #(H + PH); forever begin clk_n = 1; #H clk_n = 0; #H; end end
initial begin #(2 * H); forever begin clk_o = 1; #H clk_o = 0; #H; end end
reg [1:0] d4 = 0; always @(posedge clk) begin d4 <= d4 + 2'd1; cs <= d4[1]; end      // clk_sys, edges on clk's

integer s = SEED, i, wrong = 0, diffs = 0, words = 0, wrote = 0, done = 0, strad = 0;
reg init = 1, on = 0, stop = 0;
reg  [4:0] req = 0; reg mwe = 0; reg [1:0] mbe = 0, wbe = 0; reg [15:0] mdin = 0, wdin = 0;
reg [23:0] ad [0:4];                       // 0 prog, 1 gfx, 2 main, 3 download, 4 sound
reg [15:0] ref_ [0:(1<<20)-1];
function [19:0] ix(input [23:0] w); ix = {w[23:22], w[17:0]}; endfunction               // the words of the bench (model, MB = 20)
wire [15:0] dq_n, dq_o, do_n, do_o; wire [12:0] a_n, a_o; wire [1:0] ba_n, ba_o, m_n, m_o; wire [3:0] c_n, c_o; wire oe_n, oe_o, cke_n, cke_o, rdy_n, rdy_o;
wire [4:0] ack_n, ack_o; wire [47:0] pd_n, pd_o, md_n, md_o; wire [95:0] gd_n, gd_o; wire [15:0] sd_n, sd_o;
`define P(S, C) .clk(clk), .init(init), .ready(rdy_``S), .SDRAM_DQ(dq_``S), .SDRAM_A(a_``S), .SDRAM_BA(ba_``S), .SDRAM_DQML(m_``S[0]), .SDRAM_DQMH(m_``S[1]), \
	.SDRAM_nCS(c_``S[3]), .SDRAM_nRAS(c_``S[2]), .SDRAM_nCAS(c_``S[1]), .SDRAM_nWE(c_``S[0]), .SDRAM_CKE(cke_``S), \
	.wr_req(req[3]), .wr_addr(ad[3]), .wr_din(wdin), .wr_be(wbe), .wr_ack(ack_``S[3]), .prog_req(req[0]), .prog_addr(ad[0]), .prog_dout(pd_``S), .prog_ack(ack_``S[0]), \
	.gfx_req(req[1]), .gfx_addr(ad[1]), .gfx_dout(gd_``S), .gfx_ack(ack_``S[1]), .main_req(req[2]), .main_we(mwe), .main_addr(ad[2]), .main_din(mdin), .main_be(mbe), \
	.main_dout(md_``S), .main_ack(ack_``S[2]), .snd_req(req[4]), .snd_addr(ad[4]), .snd_dout(sd_``S), .snd_ack(ack_``S[4])
sdram      dut(`P(n, 0));
sdram_de10 old(`P(o, 0));
wire dr_n = dut.dq_oe, dr_o = old.dq_oe;
assign dq_n = (oe_n && !dr_n) ? do_n : 16'hzzzz;
assign dq_o = (oe_o && !dr_o) ? do_o : 16'hzzzz;
wire [20:0] pn; wire [15:0] dn; wire on_;
assign #(CO) pn = {c_n, ba_n, a_n, m_n};
assign #(CO) dn = dq_n;
assign #(CO) on_ = dr_n;
narc_sdram_model #(.MB(20), .TUP(QUICK ? 0 : 100000000), .DI(R), .TOH(OH)) chip_n(.clk_pin(clk_n), .cke(cke_n), .cs_n(pn[20]), .ras_n(pn[19]), .cas_n(pn[18]), .we_n(pn[17]), .ba(pn[16:15]),
	.a(pn[14:2]), .dqm(pn[1:0]), .dq_i(dn), .dq_i_oe(on_), .dq_o(do_n), .dq_o_oe(oe_n));
narc_sdram_model #(.MB(20), .STRICT(0), .DI(5000)) chip_o(.clk_pin(clk_o), .cke(cke_o), .cs_n(c_o[3]), .ras_n(c_o[2]), .cas_n(c_o[1]), .we_n(c_o[0]), .ba(ba_o),
	.a(a_o), .dqm(m_o), .dq_i(dq_o), .dq_i_oe(dr_o), .dq_o(do_o), .dq_o_oe(oe_o));

task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong <= 8) $display("FAIL %0s at %0t", w, $time); end endtask
// the board's second chip: its select is the inverse of the first one's, so a deselect must be a NOP for it
always @(posedge clk_n) if (c_n[3] === 1'b1 && c_n[2:0] !== 3'b111) fail("a command to the second chip");
always @(negedge clk) if (on && {ack_n, rdy_n} !== {ack_o, rdy_o}) begin diffs = diffs + 1; if (diffs <= 4) $display("FAIL the answers differ at %0t: %b %b", $time, ack_n, ack_o); end

// one port: ask, hold until the answer, let go until the answer is gone, wait. Values change on clk_sys's edges, as in the core
genvar g;
generate for (g = 0; g < 5; g = g + 1) begin : port
	localparam integer W = g == 1 ? 6 : g == 0 || g == 2 ? 3 : 1;
	integer k, n; reg w_; reg last_v = 0; reg [23:0] last;
	initial begin
		ad[g] = 0; wait (on);
		while (!stop) begin
			@(posedge cs); if (!BUSY || g == 2 || g == 3) repeat ($random(s) & (g == 4 ? 127 : 15)) @(posedge cs);
			// writers have a quarter each to themselves, so that every read's right answer is known
			#1 ad[g] = $random(s); if (($random(s) & 3) == 0) ad[g][8:0] = 9'h1FE + ($random(s) & 1);     // across two rows
			if (last_v && ($random(s) & 1)) begin ad[g] = last; ad[g][8:0] = (($random(s) & 3) == 0) ? 9'h1FE + ($random(s) & 1) : $random(s) & 9'h1F7; end                 // half the time the row of before
			ad[g][14:4] = ad[g][14:4] % 11'h7FE;
			ad[g] = {ad[g][23:22], {4{ad[g][17]}}, ad[g][17], g == 2 || g == 3, g == 3, ad[g][14:0]};
			last = ad[g]; last_v = 1;
			w_ = g == 3;
			if (g == 3) begin wdin = $random(s); wbe = $random(s); if (wbe == 0) wbe = 3; end
			if (g == 2) begin mwe = $random(s); mdin = $random(s); mbe = $random(s); w_ = mwe; end
			if (W > 1 && !w_ && ad[g][8:0] > 512 - W) strad = strad + 1;
			req[g] = 1; n = 0;
			while (!ack_n[g] && n < 2000) begin @(posedge cs); n = n + 1; end
			if (n == 2000) begin fail("no answer"); stop = 1; end
			else if (w_) begin
				wrote = wrote + 1;
				if (g == 3) begin if (wbe[0]) ref_[ix(ad[g])][7:0] = wdin[7:0]; if (wbe[1]) ref_[ix(ad[g])][15:8] = wdin[15:8]; end
				else begin if (mbe[0]) ref_[ix(ad[g])][7:0] = mdin[7:0]; if (mbe[1]) ref_[ix(ad[g])][15:8] = mdin[15:8]; end
			end else for (k = 0; k < W; k = k + 1) begin
				words = words + 1;
					if ((g == 1 ? gd_n[16*k +: 16] : g == 0 ? pd_n[16*k +: 16] : g == 2 ? md_n[16*k +: 16] : sd_n) !== ref_[ix(ad[g] + k)]) fail("a word, DE25");
					if ((g == 1 ? gd_o[16*k +: 16] : g == 0 ? pd_o[16*k +: 16] : g == 2 ? md_o[16*k +: 16] : sd_o) !== ref_[ix(ad[g] + k)]) fail("a word, DE10");
			end
			#1 req[g] = 0; done = done + 1;
			while (ack_n[g]) @(posedge cs);
			if (done >= N) stop = 1;
		end
	end
end endgenerate

initial begin
	#1; for (i = 0; i < (1<<20); i = i + 1) begin ref_[i] = (i * 40503) ^ (i >> 7) ^ 16'h5a3c; chip_n.mem[i] = ref_[i]; chip_o.mem[i] = ref_[i]; end
	repeat (10) @(posedge clk); #1 init = 0;
	if (QUICK) begin @(negedge clk); dut.init_cnt = 16'h0410; old.init_cnt = 16'h0410; end
	while (!(rdy_n && rdy_o)) @(posedge clk);
	on = 1;
	wait (stop);
	repeat (6000) @(negedge clk);              // refresh alone
	for (i = 0; i < (1<<20); i = i + 1) if (chip_n.mem[i] !== ref_[i]) fail("a word in the chip at the end");
	$display("phase %0d ps, clock out + data in %0d ps, command skew %0d ps: %0d words read, %0d reads over a row's end, %0d writes, %0d refreshes, longest gap %0d ns",
		PH, R, CO, words, strad, wrote, chip_n.refreshes, chip_n.worst_ref / 1000);
	$display("      %0d commands to a row left open, %0d rows closed one by one", chip_n.hits, chip_n.singles);
	if (wrong + diffs + chip_n.errors == 0 && words > N && strad > N/20 && wrote > N/8 && chip_n.refreshes > 15 && chip_n.hits > N/20 && chip_n.singles > N/20) $display("PASS narc_sdram");
	else $display("FAIL narc_sdram: %0d wrong, %0d clocks differ, %0d chip errors", wrong, diffs, chip_n.errors);
	$finish;
end
initial begin repeat (400) #1000000000; $display("FAIL narc_sdram: it does not end"); $finish; end
endmodule
