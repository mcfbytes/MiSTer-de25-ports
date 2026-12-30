// SPDX-License-Identifier: GPL-3.0-or-later
// The core's whole memory module (spy_roms.sv: loader, caches, controller, input register) with pad delays against the strict
// model of the board's chip. Bytes are loaded first, then all seven readers ask at random; every word is compared.
`timescale 1ns/1ps
module test;
localparam real PER = 20.8333, PH = `PH_NS, TCK = `TPAD_CK, TCM = `TPAD_CK + 0.5, TIN = `TPAD_IN;
reg clk = 0, clk_ph = 0, rst = 1, rfsh = 0;
always #(PER/2.0) clk = ~clk;
always @(clk) clk_ph <= #(PH) clk;

reg dl = 0, wr = 0; reg [7:0] d = 0; reg [26:0] ad = 0; wire busy;
wire [15:0] dq_f, dq_c; wire [12:0] a; wire [1:0] ba; wire ml, mh, nwe, ncas, nras, ncs, cke;
reg  [16:0] fa = 0, aa = 0, bk = 0; reg [17:0] oa = 0; reg [18:0] p0 = 0, p1 = 0; reg [3:0] cs = 0; reg [1:0] pcs = 0;
wire [31:0] fd, add, bd, od, pd0, pd1; wire [3:0] ok; wire [1:0] pok;
spy_roms #(.GFX_RESET_INPUT(1)) uut(.clk(clk), .clk_sdram(`CLK_DQ), .reset(rst), .rfsh(rfsh), .gfx_reset(1'b0), .downloading(dl), .ioctl_wr(wr),
	.ioctl_index(8'd0), .ioctl_data(d), .ioctl_addr(ad), .ioctl_wait(busy), .image_ready(), .load_error(),
	.main_addr(18'd0), .main_cs(1'b0), .main_data(), .main_ok(), .f_addr(fa), .a_addr(aa), .b_addr(bk), .o_addr(oa),
	.f_cs(cs[0]), .a_cs(cs[1]), .b_cs(cs[2]), .o_cs(cs[3]), .f_data(fd), .a_data(add), .b_data(bd), .o_data(od),
	.f_ok(ok[0]), .a_ok(ok[1]), .b_ok(ok[2]), .o_ok(ok[3]), .sound_addr(15'd0), .sound_cs(1'b0), .sound_data(), .sound_ok(),
	.pcm0_addr(p0), .pcm1_addr(p1), .pcm_cs(pcs), .pcm0_data(), .pcm1_data(), .pcm_ok(pok), .pcm0_block(pd0), .pcm1_block(pd1),
	.sdram_dq(dq_f), .sdram_a(a), .sdram_ba(ba), .sdram_dqml(ml), .sdram_dqmh(mh), .sdram_nwe(nwe), .sdram_ncas(ncas), .sdram_nras(nras),
	.sdram_ncs(ncs), .sdram_cke(cke));

// the pads; the two directions of DQ are apart, as each has its own delay
wire oe = uut.sdram_write_enable;
reg ck_r = 0, oe_r = 0; reg [21:0] cm_r = 0; reg [15:0] dqo_r = 0, dqi_p;
always @(clk_ph) ck_r <= #(TCK) clk_ph;
always @(*) cm_r  <= #(TCM) {cke, ncs, nras, ncas, nwe, ba, mh, ml, a};
always @(*) dqo_r <= #(TCM) uut.sdram_write_data;
always @(*) oe_r  <= #(TCM) oe;
assign dq_c = oe_r ? dqo_r : 16'hzzzz;
always @(dq_c) dqi_p <= #(TIN) dq_c;
assign dq_f = oe ? 16'hzzzz : dqi_p;
integer errors, reads, writes, acts, refreshes, long_acts;
spy_sdram_strict chip(.clk(ck_r), .cke(cm_r[21]), .ncs(cm_r[20]), .nras(cm_r[19]), .ncas(cm_r[18]), .nwe(cm_r[17]), .ba(cm_r[16:15]), .dqm(cm_r[14:13]),
	.a(cm_r[12:0]), .dq(dq_c), .fpga_oe(oe_r), .errors(errors), .reads(reads), .writes(writes), .acts(acts), .refreshes(refreshes), .long_acts(long_acts));

// a line of 384 pixels at 6 MHz, 64 of them blank
always begin #(PER*8*64) rfsh = 0; #(PER*8*320) rfsh = 1; end

// what a halfword of the image must read as: the byte loaded, or the model's own word for that place
localparam LOAD = 640;
reg [7:0] img [0:'h230000-1]; reg have [0:'h230000-1];
function [15:0] want(input [1:0] b, input [21:0] w); reg [23:0] k;
	begin
		k = {b, w[20:9], w[21], w[8:0]};
		want = {k[7:0], k[15:8]} ^ {14'd0, b} ^ {k[21:16], 10'd0} ^ 16'h5ac3;
		if (have[{w, 1'b0}] === 1'b1) want[7:0] = img[{w, 1'b0}];
		if (have[{w, 1'b1}] === 1'b1) want[15:8] = img[{w, 1'b1}];
	end
endfunction
function [31:0] want2(input [1:0] b, input [21:0] w); want2 = {want(b, w | 22'd1), want(b, w & ~22'd1)}; endfunction

integer bad = 0, shown = 0, k, r, n [0:5], mx [0:5], st [0:5]; integer ref0, need;
task check(input integer who, input good, input [31:0] got, input [31:0] exp, output done); begin
	done = 0; st[who] = st[who] + 1;
	if (good) begin
		done = 1; n[who] = n[who] + 1; if (st[who] > mx[who]) mx[who] = st[who]; st[who] = 0;
		if (got !== exp) begin bad = bad + 1; if (shown < 6) begin shown = shown + 1; $display("  reader %0d: %h, not %h at %0t", who, got, exp, $time); end end
	end
end endtask
// a new address: the next word, a loaded place or anywhere; or a pause
function [18:0] next(input [18:0] x); next = ($random % 3 != 0) ? x + 19'd1 : ($random % 3 == 0) ? {12'd0, 7'($random)} : 19'($random); endfunction
reg dn;
always @(posedge clk) if (uut.image_ready && !uut.prog_en) begin
	if (cs[0]) begin check(0, ok[0], fd,  want2(2'd0, 22'h14000 + {fa, 1'b0}), dn); if (dn) begin fa <= 17'(next(fa)); cs[0] <= $random % 4 != 0; end end else cs[0] <= $random % 8 == 0;
	if (cs[1]) begin check(1, ok[1], add, want2(2'd0, 22'h14000 + {aa, 1'b0}), dn); if (dn) begin aa <= 17'(next(aa)); cs[1] <= $random % 4 != 0; end end else cs[1] <= $random % 8 == 0;
	if (cs[2]) begin check(2, ok[2], bd,  want2(2'd1, 22'h14000 + {bk, 1'b0}), dn); if (dn) begin bk <= 17'(next(bk)); cs[2] <= $random % 4 != 0; end end else cs[2] <= $random % 8 == 0;
	if (cs[3]) begin check(3, ok[3], od,  want2(2'd3, 22'h54000 + {oa, 1'b0}), dn); if (dn) begin oa <= 18'(next(oa)); cs[3] <= $random % 4 != 0; end end else cs[3] <= $random % 8 == 0;
	if (pcs[0]) begin check(4, pok[0], pd0, want2(2'd2, 22'hd8000 + p0[17:1]), dn); if (dn) begin p0 <= {1'b0, 18'(next(p0 >> 2) << 2)}; pcs[0] <= 0; end end else pcs[0] <= $random % 64 == 0;
	if (pcs[1]) begin check(5, pok[1], pd1, want2(2'd2, 22'hf8000 + p1[17:1]), dn); if (dn) begin p1 <= {1'b0, 18'(next(p1 >> 2) << 2)}; pcs[1] <= 0; end end else pcs[1] <= $random % 64 == 0;
end
task load(input [26:0] from); for (k = 0; k < LOAD; k = k + 1) begin
	while (busy) @(negedge clk);
	ad = from + k; d = $random; img[ad] = d; have[ad] = 1; wr = 1; @(negedge clk); wr = 0; @(negedge clk);
end endtask
initial begin
	for (k = 0; k < 6; k = k + 1) begin n[k] = 0; mx[k] = 0; st[k] = 0; end
	repeat (20) @(negedge clk); rst = 0; @(negedge uut.init); @(negedge clk);
	dl = 1; @(negedge clk);
	load(27'h28000); load(27'h28000 + 27'h80000 - LOAD); load(27'ha8000); load(27'h1b0000); load(27'h1f0000);
	while (busy) @(negedge clk);
	dl = 0; repeat (30) @(negedge clk);
	force uut.image_ready = 1'b1;                    // five pieces of the image, not all of it
	ref0 = refreshes; #(`RUN_US * 1000.0); need = `RUN_US * 8192 / 64000;
	$display("checked words %0d %0d %0d %0d %0d %0d, %0d wrong, longest wait %0d %0d %0d %0d %0d %0d clocks", n[0], n[1], n[2], n[3], n[4], n[5], bad, mx[0], mx[1], mx[2], mx[3], mx[4], mx[5]);
	$display("chip: %0d errors, %0d reads, %0d writes, %0d actives, %0d refreshes (at least %0d needed)", errors, reads, writes, acts, refreshes - ref0, need);
	if (errors == 0 && bad == 0 && n[0] > `RUN_US && n[1] > `RUN_US && n[2] > `RUN_US && n[3] > `RUN_US && n[4] > `RUN_US / 8 && n[5] > `RUN_US / 8
		&& writes == 7 * LOAD && (`RUN_US < 1000 || refreshes - ref0 >= need)) $display("PASS"); else $display("FAIL");
	$finish;
end
endmodule
