// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/xybots_sdram.sh: xybots_sdram's DE25 form (n) on the strict chip and its DE10 text (o) on a lenient one,
// the same clock and requests for both. Commands, ready and valid must be equal on every clock, and every word right.
`timescale 1ps/1ps
module xybots_sdram_tb;
// PH: the SDRAM clock's phase. R: clock out plus data in. CO: how much later than the clock pin the other pins change.
parameter integer SEED = 1, N = 200000, PH = 8730, R = 4200, CO = 0;
localparam integer H = 8730;               // half of 17.460 ns
reg clk = 0, clk_n = 0, clk_o = 0;
initial forever begin #H clk = 1; #H clk = 0; end
initial begin #(H + PH); forever begin clk_n = 1; #H clk_n = 0; #H; end end
initial begin #(H + 13095); forever begin clk_o = 1; #H clk_o = 0; #H; end end

integer s = SEED, i, wrong = 0, diffs = 0, words = 0, wrote = 0, left_n = 0, left_o = 0;
reg rst = 1, req = 0, we = 0, on = 0; reg [23:0] addr = 0; reg [15:0] wd = 0; reg [1:0] bl = 0;
reg [15:0] ref_ [0:(1<<21)-1]; reg [20:0] at_n, at_o;
`define SIDE(S) \
wire [15:0] dq_``S, do_``S, rd_``S; wire [12:0] a_``S; wire [1:0] ba_``S; wire cs_``S, we_``S, ras_``S, cas_``S, cke_``S, oe_``S, ml_``S, mh_``S, v_``S, rdy_``S; \
assign dq_``S = oe_``S ? do_``S : 16'hzzzz;
`define PORTS(S) .clk(clk), .reset(rst), .addr(addr), .wdata(wd), .we(we), .blen(bl), .req(req), .rdata(rd_``S), .valid(v_``S), .ready(rdy_``S), \
	.SDRAM_DQ(dq_``S), .SDRAM_A(a_``S), .SDRAM_BA(ba_``S), .SDRAM_DQML(ml_``S), .SDRAM_DQMH(mh_``S), .SDRAM_CKE(cke_``S), .SDRAM_nCS(cs_``S), \
	.SDRAM_nRAS(ras_``S), .SDRAM_nCAS(cas_``S), .SDRAM_nWE(we_``S)
`SIDE(n)
`SIDE(o)
xybots_sdram      dut(.clk_sdram(clk_n), `PORTS(n));
xybots_sdram_de10 old(`PORTS(o));
wire [21:0] pn; wire [15:0] dn; wire on_;
assign #(CO) pn = {cke_n, cs_n, ras_n, cas_n, we_n, ba_n, a_n, mh_n, ml_n};
assign #(CO) dn = dq_n;
assign #(CO) on_ = dut.dqoe_r;
xybots_sdram_model #(.DI(R)) chip_n(.clk_pin(clk_n), .cke(pn[21]), .cs_n(pn[20]), .ras_n(pn[19]), .cas_n(pn[18]), .we_n(pn[17]), .ba(pn[16:15]),
	.a(pn[14:2]), .dqm(pn[1:0]), .dq_i(dn), .dq_i_oe(on_), .dq_o(do_n), .dq_o_oe(oe_n));
xybots_sdram_model #(.STRICT(0), .DI(3000)) chip_o(.clk_pin(clk_o), .cke(cke_o), .cs_n(cs_o), .ras_n(ras_o), .cas_n(cas_o), .we_n(we_o), .ba(ba_o),
	.a(a_o), .dqm({mh_o, ml_o}), .dq_i(dq_o), .dq_i_oe(old.dqoe_r), .dq_o(do_o), .dq_o_oe(oe_o));

task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong <= 8) $display("FAIL %0s at %0t", w, $time); end endtask
// the bank and address count only with a command that takes them
wire use_ = {ras_o, cas_o, we_o} != 3'b111 && {ras_o, cas_o, we_o} != 3'b001;
wire [21:0] cn = {cs_n, ras_n, cas_n, we_n, use_ ? {ba_n, a_n} : 15'd0, mh_n, ml_n, v_n}, co = {cs_o, ras_o, cas_o, we_o, use_ ? {ba_o, a_o} : 15'd0, mh_o, ml_o, v_o};
always @(negedge clk) if (!rst) begin
	if (^cn !== 1'bx || on) if (cn !== co || rdy_n !== rdy_o) begin diffs = diffs + 1; if (diffs <= 4) $display("FAIL the two forms differ at %0t: %h %h", $time, cn, co); end
	if (v_n) begin words = words + 1; if (rd_n !== ref_[at_n]) fail("a word, DE25"); at_n = at_n + 1; left_n = left_n - 1; end
	if (v_o) begin if (rd_o !== ref_[at_o]) fail("a word, DE10"); at_o = at_o + 1; left_o = left_o - 1; end
end
initial begin
	#1; for (i = 0; i < (1<<21); i = i + 1) begin ref_[i] = (i * 40503) ^ (i >> 5) ^ 16'h5a3c; chip_n.mem[i] = ref_[i]; chip_o.mem[i] = ref_[i]; end
	repeat (10) @(posedge clk); #1 rst = 0;
	while (!(rdy_n && rdy_o)) @(posedge clk);
	on = 1;
	for (i = 0; i < N; i = i + 1) begin
		@(negedge clk);
		while (!(rdy_n && rdy_o)) @(negedge clk);
		if (left_n != 0 || left_o != 0) fail("words are missing");
		if (($random(s) & 7) == 0) repeat ($random(s) & 63) @(negedge clk);
		while (!(rdy_n && rdy_o)) @(negedge clk);
		addr = (($random(s) & 3) == 0) ? {addr[23:3] + 21'd1, 3'd0} : $random(s); addr = addr % 24'h060000; we = ($random(s) & 3) == 0; wd = $random(s);
		case ($random(s) & 3) 0: bl = 0; 1: bl = 1; default: bl = 3; endcase
		addr[1:0] = addr[1:0] & ~bl;
		if (we) begin ref_[addr[20:0]] = wd; wrote = wrote + 1; end
		else begin at_n = addr[20:0]; at_o = addr[20:0]; left_n = bl + 1; left_o = bl + 1; end
		req = 1; @(negedge clk); req = 0;
	end
	repeat (2000) @(negedge clk);             // refresh alone
	for (i = 0; i < 24'h060000; i = i + 1) if (chip_n.mem[i] !== ref_[i]) fail("a word in the chip at the end");
	$display("phase %0d ps, clock out + data in %0d ps, command skew %0d ps: %0d words read, %0d written, %0d refreshes, longest gap %0d ns, mean %0d ns",
		PH, R, CO, words, wrote, chip_n.refreshes, chip_n.worst_ref / 1000, chip_n.mean_ref / 1000);
	if (chip_n.mean_ref == 0 || chip_n.mean_ref > 7812500) fail("refreshes too few");
	if (wrong + diffs + chip_n.errors == 0 && words > N && wrote > N/8 && chip_n.refreshes > 50) $display("PASS xybots_sdram");
	else $display("FAIL xybots_sdram: %0d wrong, %0d clocks differ, %0d chip errors", wrong, diffs, chip_n.errors);
	$finish;
end
endmodule
