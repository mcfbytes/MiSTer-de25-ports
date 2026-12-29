// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/sgb_clksw.sh's bench: de25/rtl/pll.sv with its selectors, the SDRAM controller on its strict chip and a
// DDR port, region switches under reads. The core has no reset at a switch: no read, edge or word may be lost.
`timescale 1ps/1ps

module sgb_clksw_tb;
parameter integer SWITCHES = 12, START = 1234, SEED = 1;
defparam u.pll_vid.START = START;

reg clk50 = 0; initial begin #50000; forever #10000 clk50 = ~clk50; end
reg pal = 0, rst_ntsc = 1; initial #400000 rst_ntsc = 0;
wire clk_mem, clk_sys, clk_vid, clk_ph, locked;
reg ddr_idle = 0;
pll u(.refclk(1'b0), .permit_cal(1'b1), .refclk_ntsc(1'b0), .rst_ntsc(rst_ntsc), .clk_fab(clk50), .pal(pal),
	.ddr_idle(ddr_idle), .clk_mem(clk_mem), .clk_sys(clk_sys), .clk_vid(clk_vid), .clk_ph(clk_ph), .locked(locked));

integer seed = SEED, bad = 0, i;
task fail(input [8*40-1:0] why); begin bad = bad + 1; if (bad < 12) $display("FAIL %0s at %0t", why, $time); end endtask

// no pulse shorter than the faster set's, on any output; clk_vid rises on clk_mem's edges 1 and 3 after clk_sys's, twice a period, and once more (6) after clk_sys has stopped
time em = 0, es = 0, ep = 0, ev = 0;
always @(clk_mem) begin if (em != 0 && $time - em < 5800) fail("short clk_mem pulse"); em = $time; end
always @(clk_ph)  begin if (ep != 0 && $time - ep < 5800) fail("short clk_ph pulse"); ep = $time; end
always @(clk_sys) begin if (es != 0 && $time - es < 23200) fail("short clk_sys pulse"); es = $time; end
always @(clk_vid) begin if (ev != 0 && $time - ev < 11600) fail("short clk_vid pulse"); ev = $time; end
integer mcnt = 0, nvid = 0, v0;
always @(posedge clk_sys) mcnt = 0;
always @(posedge clk_mem) #1 mcnt = mcnt + 1; // M0's own edge counts 1
always @(posedge clk_vid) begin #2 nvid = nvid + 1; if (mcnt != 2 && mcnt != 4 && mcnt != 6) fail("clk_vid off clk_sys"); end
// clk_sys never runs without clk_mem
always @(posedge clk_sys) if ($time - em > 100) fail("clk_sys edge without clk_mem's");

wire [15:0] dq, q0; wire [7:0] q1; wire [12:0] a; wire [1:0] ba; wire ml, mh, cs, we, ras, cas, sck;
reg rd0 = 0, wr0 = 0, rd1 = 0; reg [24:0] a0 = 0, a1 = 0; reg [15:0] d0 = 0;
reg [1:0] is = 2'b11; always @(posedge clk_mem or negedge locked) if (~locked) is <= 2'b11; else is <= {is[0], 1'b0};
sdram S(.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_BA(ba), .SDRAM_nCS(cs), .SDRAM_nWE(we),
	.SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CLK(sck), .SDRAM_CKE(), .init(is[1]), .clk(clk_mem), .clk_ph(clk_ph),
	.clk_sys(clk_sys), .ch0_addr(a0), .ch0_rd(rd0), .ch0_wr(wr0), .ch0_word(1'b1), .ch0_din(d0), .ch0_dout(q0),
	.ch1_addr(a1), .ch1_rd(rd1), .ch1_dout(q1));
reg cc = 0; always @(sck) cc <= #1000 sck;
sgb_sdram_model #(.TCK(11640)) M(.clk(cc), .a(a), .ba(ba), .ncs(cs), .nras(ras), .ncas(cas), .nwe(we), .dqml(ml), .dqmh(mh), .dq(dq));

// traffic with no gap: BIOS strobes every 6 clk_sys, ROM reads every 16; the words are a function of the address
function [15:0] w0(input [24:0] x); w0 = {x[8:1] ^ 8'h5A, x[8:1]}; endfunction
function [15:0] w1(input [24:0] x); w1 = {x[8:1], ~x[8:1]}; endfunction
integer reads = 0; reg run = 0;
initial begin
	wait (locked); #250000000;
	for (i = 0; i < 256; i = i + 1) begin
		@(posedge clk_sys) begin a0 <= #1 25'd2 * i; d0 <= #1 w0(25'd2 * i); wr0 <= #1 1; end @(posedge clk_sys) wr0 <= #1 0; repeat (5) @(posedge clk_sys);
		@(posedge clk_sys) begin a0 <= #1 25'h1000000 + 25'd2 * i; d0 <= #1 w1(25'd2 * i); wr0 <= #1 1; end @(posedge clk_sys) wr0 <= #1 0; repeat (5) @(posedge clk_sys);
	end
	run = 1;
	forever begin
		@(posedge clk_sys); a0 <= #1 {16'd0, $random(seed)} & 25'h1FE; rd0 <= #1 1;
		@(posedge clk_sys); rd0 <= #1 0; repeat (2) @(posedge clk_sys); rd0 <= #1 1; @(posedge clk_sys); rd0 <= #1 0;
		@(posedge clk_sys); #20000; reads = reads + 1; if (q0 !== w0(a0)) fail("a BIOS word");
	end
end
initial begin
	wait (run);
	forever begin
		@(posedge clk_sys); a1 <= #1 25'h1000000 | ($random(seed) & 25'h1FF); rd1 <= #1 1;
		repeat (3) @(posedge clk_sys); #40000; reads = reads + 1;
		if (q1 !== (a1[0] ? w1(a1) >> 8 : w1(a1) & 8'hFF)) fail("a ROM byte");
		repeat (3) @(posedge clk_sys); rd1 <= #1 0; repeat (9) @(posedge clk_sys);
	end
end
// the DDR port: a request of clk_sys's owes its answer for up to 12 us; clk_mem must not stop before it has come
integer owe = 0; reg rq = 0, ak = 0; time t_mem = 0;
always @(posedge clk_sys) if (run && rq == ak && ($random(seed) & 31) == 0) rq <= #1 ~rq;
always @(posedge clk_mem) begin
	if (t_mem != 0 && $time - t_mem > 30000 && owe != 0) fail("clk_mem stopped with a DDR word owed");
	t_mem = $time;
	if (owe > 1) owe = owe - 1;
	else if (owe == 1) begin owe = 0; ak <= #1 rq; end
	else if (rq != ak) owe = 20 + ($random(seed) & 1023);
	ddr_idle <= #1 (owe == 0) & (rq == ak);
end

integer s; time t0, tmax = 0; time p0; integer r0;
always @(negedge locked) if ($time > 1000000) fail("locked fell");
initial begin
	wait (run); #20000000;
	for (s = 0; s < SWITCHES; s = s + 1) begin
		#(($random(seed) & 262143) * 40);
		pal = ~pal; t0 = $time;
		if (s % 4 == 3) begin #3000000 pal = ~pal; #300000 pal = ~pal; end // changed again while switching
		wait (u.cur == ~pal && u.st == 3'd2); if ($time - t0 > tmax) tmax = $time - t0;
		repeat (20) @(posedge clk_sys);
		@(posedge clk_sys) p0 = $time; v0 = nvid; repeat (100) @(posedge clk_sys);
		if (nvid - v0 != 200) fail("clk_vid is not clk_sys x 2");
		if (($time - p0) / 400 != (pal ? 11746 : 11640)) fail("clk_sys at the wrong rate");
		r0 = reads; #20000000; if (reads - r0 < 50) fail("traffic stopped");
	end
	$display("%0d switches, %0d reads, longest %0d ns; initialisations %0d; model tRCD %0d tRP %0d tRC %0d tRFC %0d setup %0d hold %0d",
		SWITCHES, reads, tmax / 1000, M.n_mode, M.v_trcd, M.v_trp, M.v_trc, M.v_trfc, M.v_setup, M.v_hold);
	if (M.n_mode != 1 || M.v_trcd || M.v_trp || M.v_trc || M.v_trfc || M.v_trrd || M.v_noact || M.v_actopen || M.v_refopen || M.v_dqclash) fail("the chip's rules");
	if (bad == 0) $display("PASS"); $finish;
end
initial #3000000000 begin fail("time out"); $finish; end
endmodule
