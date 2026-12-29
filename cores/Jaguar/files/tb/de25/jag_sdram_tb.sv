// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/jag_sdram.sh: de25/rtl/jag_sdram.sv alone, on the strict chip. A console-shaped command stream (the shortest
// gaps between two commands are those jag_core.sh finds on the real console, or shorter), cartridge reads and writes,
// a download at the mailbox's rate, and resets at any moment. Every read is checked against a shadow of the writes,
// in time for the clock edge on which Tom takes it, and until the next one.
`timescale 1ps/1ps
module jag_sdram_tb;
parameter N = 200000, PH = 4006, XR = 4800, GAP = 6, HOT = 0;
localparam T = 9402;
reg clk = 0, ck2 = 0;
initial begin #1000; forever begin clk = 1; #(T/2); clk = 0; #(T/2); end end
initial begin #(1000 + PH); forever begin ck2 = 1; #(T/2); ck2 = 0; #(T/2); end end

wire [15:0] dq;
wire [12:0] a;
wire  [1:0] ba;
wire ql, qh, ncs, nwe, nras, ncas, cke, ck;
reg         init = 1, rq_r = 0, rq_w = 0, rq_f = 0, rq_a = 0, rq_p = 0, c_rq = 0, c_rnw = 1, c_ext = 0, selfr = 1;
reg  [10:3] raddr = 0;
reg   [9:0] caddr = 0;
reg  [63:0] din = 0;
reg   [7:0] be = 0;
reg  [23:1] c_a = 0;
reg  [15:0] c_d = 0;
reg   [1:0] c_be = 3;
reg  [23:0] page = 24'h543210;
wire [63:0] dout;
wire [31:0] c_q;
wire        c_ready, c_busy;

sdram dut(.init(init), .clk(clk), .clk_ph(ck2), .SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(ql), .SDRAM_DQMH(qh), .SDRAM_BA(ba),
	.SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_CKE(cke), .SDRAM_CLK(ck),
	.ch1_addr(raddr), .ch1_caddr(caddr), .ch1_dout(dout), .ch1_din(din), .ch1_reqr(rq_r), .ch1_reqw(rq_w), .ch1_ref(rq_f), .ch1_act(rq_a),
	.ch1_pch(rq_p), .ch1_be(be), .ch2_addr(c_a), .ch2_addr_ext(c_ext), .ch2_dout(c_q), .ch2_din(c_d), .ch2_req(c_rq), .ch2_rnw(c_rnw),
	.ch2_be(c_be), .ch2_ready(c_ready), .ch2_busy(c_busy), .ch2_page(page), .self_refresh(selfr));
jag_sdram_model #(.TCK(T), .WLOG(16), .XRET(XR)) chip(.clk(ck), .a(a), .ba(ba), .ncs(ncs), .nras(nras), .ncas(ncas), .nwe(nwe), .dqml(ql), .dqmh(qh), .dq(dq));

integer g = 5, i, k, errs = 0, reads = 0, writes = 0, rows = 0, crd = 0, cwr = 0, resets = 0, held = 0, dl = 0, play = 0;
reg [63:0] sh [0:262143];              // DRAM
reg [15:0] cs [0:65535];               // cartridge words 0-32767, BIOS words above
reg  [9:0] row;
reg        exp_on = 0;
reg [63:0] exp = 0;
integer    exp_t = 0, cyc = 0;
always @(posedge clk) begin
	cyc = cyc + 1;
	if (play && (dut.q_rd | dut.q_wr | dut.q_ref | dut.q_act | dut.q_pch)) held = held + 1;
end
function integer rnd(input integer n); rnd = $unsigned($random(g)) % n; endfunction
function [63:0] rnd64(input integer d); rnd64 = {$random(g), $random(g)}; endfunction
task err(input [8*24-1:0] w); begin errs = errs + 1; if (errs < 10) $display("ERROR %0s at %0t", w, $time); end endtask
task tick(input integer n); repeat (n) begin @(posedge clk); #1; end endtask

// a read is whole after the sixth clock edge past its request's (Tom latches it on the seventh), and stays so
task check;
	begin
		if (exp_on && dout !== exp) begin
			err("DRAM read"); if (errs < 10) $display("  %h, not %h", dout, exp);
		end
	end
endtask
task rd(input [7:0] c, input integer gap);
	begin
		raddr = c; rq_r = 1; tick(1); rq_r = 0; raddr = $random(g); reads = reads + 1;
		exp = sh[{row, c}]; exp_on = 1; tick(6); check; tick(gap - 7); check; exp_on = 0;
	end
endtask
task wr(input [7:0] c, input integer gap);
	begin
		caddr = {2'b00, c}; din = rnd64(0); be = $random(g); rq_w = 1;
		for (k = 0; k < 8; k = k + 1) if (be[k]) sh[{row, c}][8*k +: 8] = din[8*k +: 8];
		tick(1); rq_w = 0; caddr = $random(g); din = rnd64(0); be = $random(g); writes = writes + 1; tick(gap - 1);
	end
endtask
function [15:0] ci(input ext, input [23:1] ad); ci = {ext, ad[15:1]}; endfunction
task cwrite(input ext, input [23:1] ad, input [15:0] d, input [1:0] b);
	begin
		c_ext = ext; c_a = ad; c_d = d; c_be = b; c_rnw = 0; c_rq = 1; tick(1); c_rq = 0; c_d = $random(g); c_be = $random(g); c_rnw = 1; cwr = cwr + 1;
		if (b[0]) cs[ci(ext, ad)][7:0] = d[7:0];
		if (b[1]) cs[ci(ext, ad)][15:8] = d[15:8];
	end
endtask
task cread(input ext, input [23:1] ad);
	begin
		c_ext = ext; c_a = ad; c_rnw = 1; c_rq = 1; tick(1); c_rq = 0; c_a = $random(g); crd = crd + 1; tick(8);
		if (c_q !== {cs[ci(ext, ad)], cs[ci(ext, ad | 1)]}) begin err("cartridge read"); if (errs < 10) $display("  %h, not %h", c_q, {cs[ci(ext, ad)], cs[ci(ext, ad | 1)]}); end
	end
endtask
function [23:1] cad(input ext, input [14:0] x); cad = ext ? 23'h7F0000 | x : {8'd0, x}; endfunction

task load(input ext, input integer first, input integer n);    // as Jaguar.sv's loader: ioctl_wr, loader_wr one clock on
	begin
		selfr = 1; tick(10);
		for (i = first; i < first + n; i = i + 1) begin
			tick(1); cwrite(ext, cad(ext, i), $random(g), 2'b11); tick(GAP - 5);
			while (!c_ready) tick(1);
			tick(3); dl = dl + 1;
		end
		tick(20);
	end
endtask
integer kind, n, prev;
task burst;     // a row: reads and writes with the console's shortest gaps and longer ones
	begin
		row = $random(g); caddr = row; rq_a = 1; tick(1); rq_a = 0; caddr = $random(g); rows = rows + 1;
		n = 1 + rnd(8); prev = 0;
		kind = rnd(3);
		tick(kind == 0 ? 1 : 2 + rnd(9));
		for (i = 0; i < n; i = i + 1) begin
			if (rnd(5) < 3) rd($random(g), 7 + rnd(6)); else wr($random(g), 5 + rnd(8));
		end
		rq_p = 1; tick(1); rq_p = 0; tick(2 + rnd(6));
	end
endtask
task refresh; begin rq_f = 1; tick(1); rq_f = 0; tick(10 + rnd(10)); end endtask
// HOT: commands closer together than the console's, so that the controller has to hold some back
task hot;
	begin
		row = $random(g); caddr = row; rq_a = 1; tick(1); rq_a = 0; tick(3);
		raddr = $random(g); rq_r = 1; tick(1); rq_r = 0; tick(4); wr(7, 14); rd(7, 8);
		wr(9, 5); rq_p = 1; tick(1); rq_p = 0; tick(4);
		cwrite(0, cad(0, 40), $random(g), 3); while (c_busy) tick(1); cwrite(0, cad(0, 41), $random(g), 3); tick(16); cread(0, cad(0, 40)); tick(4);
		row = $random(g); caddr = row; rq_a = 1; tick(1); rq_a = 0; tick(1); rq_p = 1; tick(1); rq_p = 0; tick(10); rq_f = 1; tick(1); rq_f = 0; tick(3);
		caddr = row; rq_a = 1; tick(1); rq_a = 0; tick(12); rd(3, 8); rq_p = 1; tick(1); rq_p = 0; tick(4);
	end
endtask
integer x;
initial begin
	for (i = 0; i < 262144; i = i + 1) sh[i] = rnd64(0);
	for (i = 0; i < 65536; i = i + 1) cs[i] = 0;
	tick(20); init = 0;
	@(posedge c_ready); tick(5);
	$display("ready %0d ns after the reset", $time / 1000);
	for (i = 0; i < 262144; i = i + 1) for (k = 0; k < 4; k = k + 1) chip.mem[(i[17:8] << 10) + (i[7:0] << 2) + k] = sh[i] >> (16 * (k ^ 1));
	load(0, 0, 4096); load(1, 0, 2048); load(1, 30000, 200);
	selfr = 0; tick(12);
	for (x = 0; x < 300; x = x + 1) begin cread(0, cad(0, rnd(2048) * 2)); tick(rnd(5)); cread(1, cad(1, rnd(1024) * 2)); tick(rnd(3)); end
	if (HOT) for (x = 0; x < 300; x = x + 1) hot;
	cyc = 0; play = 1;
	while (cyc < N) begin
		case (rnd(8))
			0: refresh;
			1: begin x = rnd(2); cread(x, cad(x, rnd(1024) * 2)); tick(rnd(4)); end
			2: begin x = rnd(2048); cwrite(0, cad(0, x), $random(g), 1 + rnd(3)); while (c_busy) tick(1); tick(rnd(8)); if (rnd(2)) begin while (!c_ready) tick(1); cread(0, cad(0, x & ~1)); end else tick(8); end
			default: burst;
		endcase
		if (rnd(400) == 0) begin        // the console is reset at any moment, a row open or not, then runs again
			play = 0; tick(12); resets = resets + 1;
			row = $random(g); caddr = row; rq_a = 1; tick(1); rq_a = 0; tick(rnd(12)); selfr = 1; tick(2000 + rnd(1000)); rq_p = rnd(2); tick(1); rq_p = 0; tick(8);
			selfr = 0; tick(12); play = 1;
		end
	end
	// init (a lost PLL lock) restarts the controller, here with a row open: the start-up list again
	play = 0; tick(12); caddr = 5; rq_a = 1; tick(1); rq_a = 0; tick(3); init = 1; tick(2); init = 0; selfr = 1; tick(3);
	while (!c_ready) tick(1);
	selfr = 0; tick(12);
	for (x = 0; x < 200; x = x + 1) begin row = $random(g); caddr = row; rq_a = 1; tick(1); rq_a = 0; tick(3); rd($random(g), 8); rq_p = 1; tick(1); rq_p = 0; tick(4); end
	$display("DRAM reads %0d writes %0d rows %0d; cartridge reads %0d writes %0d, of them %0d of a download with %0d clocks a word; resets %0d",
		reads, writes, rows, crd, cwr, dl, GAP, resets);
	chip.report("chip");
	$display("console commands held back: %0d clocks", held);
	if (errs == 0 && chip.bad(0) == 0 && held == 0 && reads > 1000 && writes > 1000) $display("PASS"); else $display("FAIL: %0d errors, %0d violations", errs, chip.bad(0));
	$finish;
end
endmodule
