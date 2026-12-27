// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/cdi_sdram.sh: rtl/sdram.sv's DE25 text on a strict chip model beside its DE10 text on another, one command
// stream. PASS: no timing violation on the DE25's chip, every word read right, and the same busy, burstdata_valid and
// dout as the DE10 text on every clock (the core counts these clocks).
`timescale 1ps/1ps
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "",
	lpm_type = "", oe_reg = "", power_up_high = "", width = 1) (
	input [width-1:0] datain_h, datain_l, input outclock, output [width-1:0] dataout,
	input aclr, aset, oe, outclocken, sclr, sset);
assign dataout = outclock ? datain_h : datain_l;
endmodule

module cdi_sdram_tb;
parameter N = 20000;
parameter SEED = 1;
localparam HALF = 16667;

reg clk = 0;
always #HALF clk = ~clk;

reg         init = 1, rd = 0, wr = 0, word = 1, burst = 0, refresh = 0;
reg  [24:0] addr = 0;
reg  [15:0] din = 0;

wire [15:0] q25, q10, dq25, dq10;
wire [12:0] a25, a10;
wire  [1:0] ba25, ba10;
wire        busy25, busy10, bv25, bv10;
wire        cs25, we25, ras25, cas25, ml25, mh25, ck25, cs10, we10, ras10, cas10, ml10, mh10, ck10;

sdram dut (.SDRAM_DQ(dq25), .SDRAM_A(a25), .SDRAM_DQML(ml25), .SDRAM_DQMH(mh25), .SDRAM_BA(ba25), .SDRAM_nCS(cs25),
	.SDRAM_nWE(we25), .SDRAM_nRAS(ras25), .SDRAM_nCAS(cas25), .SDRAM_CLK(ck25), .SDRAM_CKE(), .init(init), .clk(clk),
	.clk_out(~clk), .addr(addr), .rd(rd), .wr(wr), .word(word), .burst(burst), .refresh(refresh),
	.burstdata_valid(bv25), .din(din), .dout(q25), .busy(busy25));
sdram_de10 ref10 (.SDRAM_DQ(dq10), .SDRAM_A(a10), .SDRAM_DQML(ml10), .SDRAM_DQMH(mh10), .SDRAM_BA(ba10), .SDRAM_nCS(cs10),
	.SDRAM_nWE(we10), .SDRAM_nRAS(ras10), .SDRAM_nCAS(cas10), .SDRAM_CLK(ck10), .SDRAM_CKE(), .init(1'b0), .clk(clk),
	.addr(addr), .rd(rd), .wr(wr), .word(word), .burst(burst), .refresh(refresh),
	.burstdata_valid(bv10), .din(din), .dout(q10), .busy(busy10));
cdi_sdram_model #(.SEED(SEED)) chip25 (.clk(ck25), .a(a25), .ba(ba25), .ncs(cs25), .nras(ras25), .ncas(cas25),
	.nwe(we25), .dqml(ml25), .dqmh(mh25), .dq(dq25));
cdi_sdram_model #(.SEED(SEED)) chip10 (.clk(ck10), .a(a10), .ba(ba10), .ncs(cs10), .nras(ras10), .ncas(cas10),
	.nwe(we10), .dqml(ml10), .dqmh(mh10), .dq(dq10));

// the FPGA powers registers up at 0
initial begin
	dut.state = 0; dut.busy = 0; dut.we = 0; dut.a = 0; dut.ds = 0; dut.burstdata_valid = 0;
	ref10.state = 0; ref10.busy = 0; ref10.we = 0; ref10.a = 0; ref10.ds = 0; ref10.burstdata_valid = 0;
end

integer rs = SEED, errs = 0, diffs = 0, reads = 0, cmds = 0, i, k, op, gap;
reg [15:0] want [0:3];
reg [31:0] r;
reg        go = 0;

always @(posedge clk) if (go) begin
	if (busy25 !== busy10 || bv25 !== bv10 || ((bv25 || !busy25) && reads > 0 && q25 !== q10)) begin
		diffs = diffs + 1;
		if (diffs < 5) $display("DIFF at %0t: busy %b %b valid %b %b dout %h %h", $time, busy25, busy10, bv25, bv10, q25, q10);
	end
end

task check(input [15:0] w, input [15:0] g);
	begin
		reads = reads + 1;
		if (w !== g) begin errs = errs + 1; if (errs < 5) $display("WRONG at %0t: %h, wanted %h (%h)", $time, g, w, addr); end
	end
endtask

// What the core wrote, kept apart from the chip model: a write that reached the chip late or empty shows when read back
reg [15:0] gold [0:4*8192*512-1];
integer    back = 0;
function [15:0] expect_word(input [24:0] ad);
	reg [15:0] v;
	integer    x;
	begin
		x = chip25.idx(ad[24:23], ad[22:10], {1'b0, ad[9:1]});
		v = gold[x];
		if (^v[7:0] === 1'bx)  v[7:0]  = chip25.hash(x);
		if (^v[15:8] === 1'bx) v[15:8] = chip25.hash(x) >> 8;
		expect_word = v;
	end
endfunction

// 0 word read, 1 byte read, 2 burst read, 3 word write, 4 byte write, 5 refresh. As mcd212: a request one clock long
// with busy low; two clocks of busy low before a read or a write, one before a refresh; the address stays.
task command(input integer o);
	begin
		cmds = cmds + 1;
		if (o != 5) @(negedge clk);
		r = $random(rs); addr = r[24:0] & (r[31:30] == 0 ? 25'h07F1FFF : 25'h001040F);    // most in few words: read back
		word = !(o == 1 || o == 4); if (word) addr[0] = 0;
		burst = o == 2; if (burst) addr[2:0] = 0;
		refresh = o == 5; r = $random(rs); din = r[15:0];
		for (k = 0; k < 4; k = k + 1) want[k] = expect_word(addr ^ {22'd0, k[1:0], 1'b0});
		rd = o != 3 && o != 4; wr = !rd;
		k = chip25.idx(addr[24:23], addr[22:10], {1'b0, addr[9:1]});
		if (o < 3 && ^gold[k] !== 1'bx) back = back + 1;
		if (o == 3) gold[k] = din;
		if (o == 4) begin if (addr[0]) gold[k][15:8] = din[7:0]; else gold[k][7:0] = din[7:0]; end
		@(negedge clk); rd = 0; wr = 0;
		if (o == 2) for (k = 0; k < 4; k = k + 1) begin
			while (!bv25) @(negedge clk);
			check(want[k], q25); @(negedge clk);
		end
		while (busy25) @(negedge clk);
		if (o == 0) check(want[0], q25);
		if (o == 1) check(addr[0] ? {want[0][7:0], want[0][15:8]} : want[0], q25);
	end
endtask

integer bad;
initial begin
	repeat (9000) @(negedge clk);          // 300 us, more than CDi.sv holds init
	if (chip25.n_act + chip25.n_rd + chip25.n_wr + chip25.n_ref + chip25.n_pre + chip25.n_mode != 0) begin
		errs = errs + 1; $display("FAIL a command under init");
	end
	init = 0;
	repeat (200) @(negedge clk);
	if (chip25.n_mode != 1 || chip25.n_ref_pre_mrs < 8 || chip25.n_pre != 1) begin
		errs = errs + 1; $display("FAIL the init sequence");
	end
	go = 1;
	for (i = 0; i < N; i = i + 1) begin
		op = $unsigned($random(rs)) % 8; if (op > 5) op = 5;
		command(op);
		gap = $unsigned($random(rs)) % 4;
		if (gap == 3) repeat (gap) @(negedge clk);
	end
	repeat (20) @(negedge clk);
	chip25.report("DE25"); chip10.report("DE10");
	bad = chip25.v_setup + chip25.v_hold + chip25.v_trcd + chip25.v_trp + chip25.v_trp_ref + chip25.v_trc + chip25.v_trfc +
		chip25.v_trrd + chip25.v_noact + chip25.v_actopen + chip25.v_refopen + chip25.v_dqclash + chip25.v_wx;
	if (chip10.v_trp_ref == 0) $display("note: the DE10 text's refresh never met a precharge in this run");
	if (errs == 0 && diffs == 0 && bad == 0 && reads > N / 8 && back > N / 16)
		$display("PASS cdi_sdram: %0d commands, %0d words read, %0d of them written before, no violation, the DE10 text's clocks", cmds, reads, back);
	else $display("FAIL cdi_sdram: %0d wrong, %0d clocks unlike the DE10 text, %0d violations", errs, diffs, bad);
	$finish;
end
endmodule
