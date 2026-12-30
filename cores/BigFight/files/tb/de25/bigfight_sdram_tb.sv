// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/bigfight_sdram.sh: the controller's DE25 form (n) on two strict chips, as the board has them, and its DE10 text (o) on a
// lenient one, the same requests for both. Commands and answers must be equal on every clock, and every word right.
`timescale 1ps/1ps
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
module de25_sdram_clk(input clk, output SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule
module bigfight_sdram_tb;
// PH: the SDRAM clock's phase, PC: the sampling clock's. R: clock out plus data in. CO: how much later than the clock pin the others change.
parameter integer SEED = 1, N = 100000, PH = 10000, PC = 10000, R = 4200, CO = 0, M = 1 << 22;   // M: how many words are used
localparam integer H = 10000;              // half of 20 ns
localparam integer EXTRA = 5140;           // the DE10 text's start-up is so many clocks shorter
reg clk = 0, clk_r = 0, clk_c = 0;
initial forever begin #H clk = 1; #H clk = 0; end
initial begin #(H + PH); forever begin clk_r = 1; #H clk_r = 0; #H; end end
initial begin #(H + PC); forever begin clk_c = 1; #H clk_c = 0; #H; end end

integer s = SEED, i, wrong = 0, diffs = 0, words = 0, wrote = 0, gap = 0, idle = 0, left = 0;
reg ini_n = 1, ini_o = 1, on = 0, req = 0, rnw = 1, busy = 0; reg [26:0] addr = 0; reg [15:0] wd = 0;
reg [15:0] ref_ [0:(1<<22)-1];
wire [15:0] dq_n, dq_o, do_n, d2_n, do_o; wire oe_n, o2_n, oe_o;
wire [12:0] a_n, a_o; wire [1:0] ba_n, ba_o; wire ml_n, mh_n, cs_n, we_n, ras_n, cas_n, cke_n, ck_n, ack_n, ml_o, mh_o, cs_o, we_o, ras_o, cas_o, cke_o, ck_o, ack_o;
wire [63:0] q_n, q_o;
`define PORTS(S) .init(ini_``S), .clk(clk), .doRefresh(1'b0), .SDRAM_DQ(dq_``S), .SDRAM_A(a_``S), .SDRAM_DQML(ml_``S), .SDRAM_DQMH(mh_``S), .SDRAM_BA(ba_``S), \
	.SDRAM_nCS(cs_``S), .SDRAM_nWE(we_``S), .SDRAM_nRAS(ras_``S), .SDRAM_nCAS(cas_``S), .SDRAM_CKE(cke_``S), .SDRAM_CLK(ck_``S), \
	.ch1_addr(27'd0), .ch1_dout(), .ch1_req(1'b0), .ch1_ack(), .ch2_addr(27'd0), .ch2_dout(), .ch2_req(1'b0), .ch2_ack(), \
	.ch3_addr(addr), .ch3_dout(q_``S), .ch3_din(wd), .ch3_be(2'b11), .ch3_req(req), .ch3_rnw(rnw), .ch3_ack(ack_``S), \
	.ch4_addr(27'd0), .ch4_dout(), .ch4_req(1'b0), .ch4_ack()
sdram      dut(`PORTS(n), .clk_ram(clk_r), .clk_cap(clk_c));
sdram_de10 old(`PORTS(o));
assign dq_n = oe_n ? do_n : 16'hzzzz;
assign dq_n = o2_n ? d2_n : 16'hzzzz;
assign dq_o = oe_o ? do_o : 16'hzzzz;
wire [20:0] pn; wire [15:0] dn; wire on_;
assign #(CO) pn = {cs_n, ras_n, cas_n, we_n, ba_n, a_n, mh_n, ml_n};
assign #(CO) dn = dq_n;
assign #(CO) on_ = dut.dq_oe;
`define CHIP(P) .ras_n(P[19]), .cas_n(P[18]), .we_n(P[17]), .ba(P[16:15]), .a(P[14:2]), .dqm(P[1:0])
bigfight_sdram_model #(.DI(R)) chip_n(.clk_pin(ck_n), .cke(cke_n), `CHIP(pn), .cs_n(pn[20]), .dq_i(dn), .dq_i_oe(on_), .dq_o(do_n), .dq_o_oe(oe_n));
bigfight_sdram_model #(.DI(R)) chip2_n(.clk_pin(ck_n), .cke(cke_n), `CHIP(pn), .cs_n(~pn[20]), .dq_i(dn), .dq_i_oe(on_), .dq_o(d2_n), .dq_o_oe(o2_n));
wire [20:0] po = {cs_o, ras_o, cas_o, we_o, ba_o, a_o, mh_o, ml_o};
bigfight_sdram_model #(.STRICT(0), .DI(3000)) chip_o(.clk_pin(ck_o), .cke(cke_o), `CHIP(po), .cs_n(cs_o), .dq_i(dq_o), .dq_i_oe(old.dq_drive !== 16'hzzzz),
	.dq_o(do_o), .dq_o_oe(oe_o));

task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong <= 8) $display("FAIL %0s at %0t", w, $time); end endtask
wire [20:0] pn_now = {cs_n, ras_n, cas_n, we_n, ba_n, a_n, mh_n, ml_n};
always @(negedge clk) if (on && {pn_now, ack_n} !== {po, ack_o}) begin
	diffs = diffs + 1; if (diffs <= 4) $display("FAIL the two forms differ at %0t: %h %h", $time, {pn_now, ack_n}, {po, ack_o});
end
// one request at a time, as rtl/bigfight_mister_memory.sv makes them: held until the toggle is answered, the next at once or after a rest
always @(negedge clk) if (on) begin
	idle = idle + 1;
	if (busy && ack_n === req) begin
		busy = 0; idle = 0;
		if (rnw) begin
			for (i = 0; i < 4; i = i + 1) begin
				words = words + 1;
				if (q_n[16*i +: 16] !== ref_[addr[22:1] + i]) fail("a word, DE25");
				if (q_o[16*i +: 16] !== ref_[addr[22:1] + i]) fail("a word, DE10");
			end
		end else wrote = wrote + 1;
		gap = ($random(s) & 1) ? 0 : $random(s) & 31;
	end
	if (busy && idle > 4000) begin fail("the controller stands still"); busy = 0; left = 0; end
	if (!busy) begin
		if (gap != 0) gap = gap - 1;
		else if (left != 0) begin
			left = left - 1; busy = 1; idle = 0; rnw = ($random(s) & 3) != 0;
			addr = ($random(s) & 1) ? addr + 8 : $random(s); addr = addr & (2 * M - 1) & (rnw ? ~7 : ~1); wd = $random(s);
			if (!rnw) ref_[addr[22:1]] = wd;
			req = ~req;
		end
	end
end
initial begin
	#1; for (i = 0; i < M; i = i + 1) begin ref_[i] = (i * 40503) ^ (i >> 5) ^ 16'h5a3c; chip_n.mem[i] = ref_[i]; chip_o.mem[i] = ref_[i]; end
	repeat (10) @(negedge clk); ini_n = 0;
	repeat (EXTRA) @(negedge clk); ini_o = 0;
	repeat (5300) @(negedge clk); on = 1; left = N;
	while (left != 0 || busy) @(negedge clk);
	repeat (3000) @(negedge clk);             // refresh alone
	for (i = 0; i < M; i = i + 1) if (chip_n.mem[i] !== ref_[i]) fail("a word in the chip at the end");
	if (chip2_n.reads + chip2_n.writes != 0) fail("a READ or WRITE to the second chip");
	if (!chip2_n.ready || chip2_n.refreshes < chip_n.refreshes - 1) fail("the second chip's start or refresh");
	$display("phase %0d ps, sampled at %0d ps, clock out + data in %0d ps, command skew %0d ps: %0d words read, %0d written, %0d refreshes, longest gap %0d ns",
		PH, PC, R, CO, words, wrote, chip_n.refreshes, chip_n.worst_ref / 1000);
	if (wrong + diffs + chip_n.errors + chip2_n.errors == 0 && words > N && wrote > N/8 && chip_n.refreshes > 20) $display("PASS bigfight_sdram");
	else $display("FAIL bigfight_sdram: %0d wrong, %0d clocks differ, %0d chip errors", wrong, diffs, chip_n.errors + chip2_n.errors);
	$finish;
end
endmodule
