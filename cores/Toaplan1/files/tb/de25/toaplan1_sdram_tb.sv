// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/toaplan1_sdram.sh: the DE25 controller (n) on the strict chip, random reads and writes with refresh. Beside it the
// DE25 text with the DE10's REFRESH and start counts (e) and the DE10 text (o): e's pins and answers equal o's on every clock.
`timescale 1ps/1ps
module toaplan1_sdram_tb;
// PH: the SDRAM clock's phase. R: clock out plus data in. CO, DC: the other pins behind the clock pin, the clock pin behind them.
parameter integer SEED = 1, N = 100000, PH = 11429, R = 4200, CO = 0, DC = 0, EQ = 1;
localparam integer H = 7143;
reg clk = 0, clk_c = 0;
initial forever begin #H clk = 1; #H clk = 0; end
initial begin #(H + PH); forever begin clk_c = 1; #H clk_c = 0; #H; end end

integer s = SEED, i, wrong = 0, diffs = 0, words = 0, wrote = 0, done = 0;
reg reset = 1, req = 0, we = 0; reg [22:0] addr = 0; reg [31:0] wd = 0;
`define SIDE(S, M) \
wire ack_``S, val_``S, cke_``S, cs_``S, ras_``S, cas_``S, we_``S, ml_``S, mh_``S; wire [31:0] q_``S; wire [12:0] a_``S; wire [1:0] ba_``S; wire [15:0] dq_``S; \
M dut_``S(.reset(reset), .sync(1'b0), .clk(clk), .we(we), .req(req), .addr(addr), .data(wd), .ack(ack_``S), .valid(val_``S), .q(q_``S), \
	.sdram_a(a_``S), .sdram_ba(ba_``S), .sdram_dq(dq_``S), .sdram_cke(cke_``S), .sdram_cs_n(cs_``S), .sdram_ras_n(ras_``S), \
	.sdram_cas_n(cas_``S), .sdram_we_n(we_``S), .sdram_dqml(ml_``S), .sdram_dqmh(mh_``S));
`SIDE(n, wrap)
`SIDE(e, wrap_eq)
`SIDE(o, wrap_de10)
wire [20:0] pn; wire [15:0] dn;
assign #(CO) pn = {cs_n, ras_n, cas_n, we_n, ba_n, a_n, mh_n, ml_n};
assign #(CO) dn = dq_n;
wire oe_n = dut_n.u.dq_oe;
wire oe_pin; assign #(CO) oe_pin = oe_n;
wire [15:0] cq; wire coe; assign dq_n = coe ? cq : 16'hzzzz;
toaplan1_sdram_model #(.DC(DC), .DI(R - DC)) chip(.clk_pin(clk_c), .cke(cke_n), .cs_n(pn[20]), .ras_n(pn[19]), .cas_n(pn[18]), .we_n(pn[17]), .ba(pn[16:15]),
	.a(pn[14:2]), .dqm(pn[1:0]), .dq_i(dn), .dq_i_oe(oe_pin), .dq_o(cq), .dq_o_oe(coe));
// the lenient chips of the equality arm: the same delays, one each, so that each sees its own controller
`define LEN(S) \
wire [15:0] cq_``S; wire coe_``S; assign dq_``S = coe_``S ? cq_``S : 16'hzzzz; \
toaplan1_sdram_model #(.STRICT(0), .DI(R)) chip_``S(.clk_pin(clk_c), .cke(cke_``S), .cs_n(cs_``S), .ras_n(ras_``S), .cas_n(cas_``S), \
	.we_n(we_``S), .ba(ba_``S), .a(a_``S), .dqm({mh_``S, ml_``S}), .dq_i(dq_``S), .dq_i_oe(1'b1), .dq_o(cq_``S), .dq_o_oe(coe_``S));
`LEN(e)
`LEN(o)

task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong <= 8) $display("FAIL %0s at %0t", w, $time); end endtask
// the board's second chip: its select is the inverse of the first one's, so a deselect must be a NOP for it
always @(posedge clk_c) if (cke_n && pn[20] === 1'b1 && pn[19:17] !== 3'b111) fail("a command to the second chip");

wire [19:0] ce = cs_e || {ras_e, cas_e, we_e} == 3'b111 ? {4'hF, ba_e, a_e, 1'b0} : {cs_e, ras_e, cas_e, we_e, ba_e, a_e, 1'b0};
wire [19:0] co = cs_o || {ras_o, cas_o, we_o} == 3'b111 ? {4'hF, ba_o, a_o, 1'b0} : {cs_o, ras_o, cas_o, we_o, ba_o, a_o, 1'b0};
always @(negedge clk) if (EQ != 0 && !reset) begin
	if ({ce, cke_e, ack_e, val_e} !== {co, cke_o, ack_o, val_o} || (val_o && q_e !== q_o) || (!cs_o && {ras_o, cas_o, we_o} == 3'b100 && dq_e !== dq_o)) begin
		diffs = diffs + 1; if (diffs <= 4) $display("FAIL the DE25 text at DE10 counts differs at %0t: %h %h", $time, ce, co);
	end
end

// expected answers, in order. A request is held until the DE25 controller takes it; e and o see the same lines.
reg [31:0] ref_ [0:(1<<14)-1];
reg [31:0] exp_ [0:3]; integer wp = 0, rp = 0;
reg [13:0] ix;
always @(negedge clk) if (val_n === 1'b1) begin
	words = words + 1;
	if (wp == rp) fail("an answer that was not asked for");
	else if (q_n !== exp_[rp & 3]) fail("a word");
	rp = rp + 1;
end
initial begin
	#1; for (i = 0; i < (1<<14); i = i + 1) begin
		ref_[i] = (i * 40503) ^ (i << 17) ^ 32'h5a3c1234;
		chip.mem[2*i] = ref_[i][31:16]; chip.mem[2*i+1] = ref_[i][15:0];
		chip_e.mem[2*i] = ref_[i][31:16]; chip_e.mem[2*i+1] = ref_[i][15:0];
		chip_o.mem[2*i] = ref_[i][31:16]; chip_o.mem[2*i+1] = ref_[i][15:0];
	end
	repeat (10) @(posedge clk); #1 reset = 0;
	repeat (14500) @(posedge clk);
	for (i = 0; i < N; i = i + 1) begin
		@(negedge clk);
		if (($random(s) & 3) == 0) repeat ($random(s) & 15) @(negedge clk);
		ix = $random(s); if (($random(s) & 3) == 0) ix = addr[0 +: 8] + 1;
		// 32-bit address: bank, 4 row bits, 8 column bits
		addr = {9'd0, ix}; addr = {ix[13:12], 9'd0, ix[11:8], ix[7:0]};
		we = ($random(s) & 3) == 0; wd = $random(s); req = 1;
		done = 0;
		while (done < 100 && ack_n !== 1'b1) begin @(negedge clk); done = done + 1; end
		if (done == 100) begin fail("no answer"); i = N; end
		else if (we) begin ref_[ix] = wd; wrote = wrote + 1; end
		else begin exp_[wp & 3] = ref_[ix]; wp = wp + 1; end
		req = 0;
	end
	repeat (2000) @(negedge clk);
	for (i = 0; i < (1<<14); i = i + 1) if ({chip.mem[2*i], chip.mem[2*i+1]} !== ref_[i]) fail("a word in the chip at the end");
	if (wp != rp) fail("answers missing");
	$display("phase %0d ps, clock out + data in %0d ps, command skew %0d ps: %0d reads, %0d writes, %0d refreshes, longest gap %0d ns",
		PH, R, CO, words, wrote, chip.refreshes, chip.worst_ref / 1000);
	if (wrong + diffs + chip.errors == 0 && words > N/2 && wrote > N/8 && chip.refreshes > 8) $display("PASS toaplan1_sdram");
	else $display("FAIL toaplan1_sdram: %0d wrong, %0d clocks differ, %0d chip errors", wrong, diffs, chip.errors);
	$finish;
end
endmodule
