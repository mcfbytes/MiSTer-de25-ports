// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv (B, CL3) beside rtl/sdram.sv (A, CL2, the DE10's text), each on its own chip model and with its
// own closed-loop clients of the same seeds, shaped as gen.sv, ASIC.vhd and MegaCD.sv drive the three ports.
`timescale 1ps/1ps

// one port's user: requests from clk_sys, waits for busy, then for its fall, latches the word, thinks, asks again
module mcd_client
#(
	parameter integer PORT = 0,
	parameter integer SEED = 1,
	parameter integer TMIN = 6,      // clk_sys cycles between an access's end and the next request
	parameter integer TVAR = 16,
	parameter integer WR = 3,        // of 8 accesses, writes
	parameter integer N = 1000,
	parameter integer ON = 1
)
(
	input             clk_sys, go,
	output reg [24:1] addr,
	output reg        r, wl, wh,
	output reg [15:0] d,
	input      [15:0] q,
	input             busy
);
integer rs, n = 0, st = 0, think = 0, lat = 0, bad = 0, checks = 0, minlat = 999, maxlat = 0;
integer hist [0:63];
real    sum = 0;
reg [15:0] shadow [0:4095];
reg  [1:0] valid [0:4095];
reg [11:0] w;
reg [31:0] x;
integer i;
initial begin
	rs = SEED; {r, wl, wh} = 0; addr = 0; d = 0;
	for (i = 0; i < 4096; i = i + 1) begin valid[i] = 0; shadow[i] = 0; end
	for (i = 0; i < 64; i = i + 1) hist[i] = 0;
end
// 4096 words spread over the port's banks, rows and columns
function [24:1] wa(input [11:0] v);
	wa = {(PORT == 0) ? 2'b10 : (PORT == 1) ? {1'b0, v[11]} : 2'b01, v[2:0], v[8:3], (PORT == 2) ? 2'b11 : 2'b00, v[11:9], v[8:3], v[2:1]};
endfunction
wire done = n >= N || ON == 0;
always @(posedge clk_sys) if (go && ON != 0 && !(st == 0 && n >= N)) case (st)
	0: if (think != 0) think <= think - 1;
	   else begin
		x = $random(rs);
		w = {x[27:25], 3'b000, x[24:19]};   // 512 words: the generator's low bits never repeat within a run
		addr <= wa(w); d <= {x[7:0], x[18:11]};
		if (x[30:28] < WR) begin
			wl <= x[31] | (PORT == 2); wh <= ~x[31] | x[27] | (PORT == 2); r <= 0;
		end else begin r <= 1; {wl, wh} <= 0; end
		lat <= 0; st <= 1;
	   end
	1: begin lat <= lat + 1; if (busy) st <= 2; end
	2: begin
		lat <= lat + 1;
		if (!busy) begin
			sum = sum + lat + 1; n = n + 1;
			if (lat + 1 < minlat) minlat = lat + 1;
			if (lat + 1 > maxlat) maxlat = lat + 1;
			hist[lat + 1 > 63 ? 63 : lat + 1] = hist[lat + 1 > 63 ? 63 : lat + 1] + 1;
			if (r) begin
				if (valid[w][0]) begin checks = checks + 1; if (q[7:0]  !== shadow[w][7:0])  bad = bad + 1; end
				if (valid[w][1]) begin checks = checks + 1; if (q[15:8] !== shadow[w][15:8]) bad = bad + 1; end
				if (bad > 0 && bad < 4 && valid[w] != 0) $display("FAIL %m read %h: %h, wrote %h (%b) at %0t", addr, q, shadow[w], valid[w], $time);
			end else begin
				if (wl) begin shadow[w][7:0] = d[7:0]; valid[w][0] = 1; end
				if (wh) begin shadow[w][15:8] = d[15:8]; valid[w][1] = 1; end
			end
			x = $random(rs);
			think <= TMIN + (TVAR ? (x[15:0] % TVAR) : 0);
			{r, wl, wh} <= 0; st <= 0;
		end
	   end
endcase
endmodule

module megacd_sdram_tb;
parameter integer T = 9312;          // clk_ram, ps (9398 for PAL)
parameter integer P = 5300;          // B's SDRAM clock phase
parameter integer X = 5000;          // chip pins to FPGA register, clock and data, ps
parameter integer N = 20000;
parameter integer SEED = 1;
parameter integer T0MIN = 8, T0VAR = 40, T1MIN = 10, T1VAR = 40, ON0 = 1, ON1 = 1, ON2 = 0;
parameter integer QUIET = 0;         // 1: quiesce B now and then
parameter integer SLACK = 0;         // thousandths by which B's mean time per access (both ports) may exceed A's: sampling noise

reg clk = 0, clk_sys = 0;
reg k = 0;
integer half = T / 2;
initial forever begin
	#(half);
	clk = 1; k = ~k; if (k) clk_sys = 1; else clk_sys = 0;
	#(T - half) clk = 0;
end

// A: the DE10's text, its altddio_out clock and pads as megacd_sdram.sh rewrites them for Icarus
reg init = 1;
wire [15:0] adq, bdq;
wire [12:0] aa, ba;  wire [1:0] aba, bba;
wire aml, amh, acs, awe, aras, acas, ack, bml, bmh, bcs, bwe, bras, bcas, bck;
wire [24:1] a0, a1, a2, b0, b1, b2;
wire [2:0] ar, awl, awh, abusy, br, bwl, bwh, bbusy;
wire [15:0] ad0, ad1, ad2, aq0, aq1, aq2, bd0, bd1, bd2, bq0, bq1, bq2;
reg go = 0;
sdram_de10 A(.SDRAM_DQ(adq), .SDRAM_A(aa), .SDRAM_DQML(aml), .SDRAM_DQMH(amh), .SDRAM_BA(aba), .SDRAM_nCS(acs),
	.SDRAM_nWE(awe), .SDRAM_nRAS(aras), .SDRAM_nCAS(acas), .SDRAM_CLK(ack), .SDRAM_CKE(), .init(init), .clk(clk),
	.addr0(a0), .rd0(ar[0]), .wrl0(awl[0]), .wrh0(awh[0]), .din0(ad0), .dout0(aq0), .busy0(abusy[0]),
	.addr1(a1), .rd1(ar[1]), .wrl1(awl[1]), .wrh1(awh[1]), .din1(ad1), .dout1(aq1), .busy1(abusy[1]),
	.addr2(a2), .rd2(ar[2]), .wrl2(awl[2]), .wrh2(awh[2]), .din2(ad2), .dout2(aq2), .busy2(abusy[2]));
// the DE10's modules at CL2: tAC 6 ns, no 80 ns tRFC, no 10 ns clock limit counted as an error
megacd_sdram_model #(.TCK(T), .TAC(6000), .THZ(6000), .TRFC(60000), .TPWR(0), .XRET(X), .SEED(3)) ma(.clk(ack), .a(aa),
	.ba(aba), .ncs(acs), .nras(aras), .ncas(acas), .nwe(awe), .dqml(aml), .dqmh(amh), .dq(adq));

reg  quiesce = 0;
wire parked;
reg  clk_ph = 0;
always @(clk) clk_ph <= #(P) clk;
`ifdef SMALL_INIT
localparam IL = 10;
`else
localparam IL = 15;
`endif
sdram #(.INIT_LOG(IL)) B(.SDRAM_DQ(bdq), .SDRAM_A(ba), .SDRAM_DQML(bml), .SDRAM_DQMH(bmh), .SDRAM_BA(bba), .SDRAM_nCS(bcs),
	.SDRAM_nWE(bwe), .SDRAM_nRAS(bras), .SDRAM_nCAS(bcas), .SDRAM_CLK(bck), .SDRAM_CKE(), .init(init), .clk(clk),
	.clk_ph(clk_ph), .quiesce(quiesce), .parked(parked),
	.addr0(b0), .rd0(br[0]), .wrl0(bwl[0]), .wrh0(bwh[0]), .din0(bd0), .dout0(bq0), .busy0(bbusy[0]),
	.addr1(b1), .rd1(br[1]), .wrl1(bwl[1]), .wrh1(bwh[1]), .din1(bd1), .dout1(bq1), .busy1(bbusy[1]),
	.addr2(b2), .rd2(br[2]), .wrl2(bwl[2]), .wrh2(bwh[2]), .din2(bd2), .dout2(bq2), .busy2(bbusy[2]));
megacd_sdram_model #(.TCK(T), .TAC(5500), .THZ(5500), .TPWR(IL == 15 ? 200000000 : 0), .NO_TRAS_LOCKOUT(1), .XRET(X), .SEED(3)) mb(.clk(bck),
	.a(ba), .ba(bba), .ncs(bcs), .nras(bras), .ncas(bcas), .nwe(bwe), .dqml(bml), .dqmh(bmh), .dq(bdq));

mcd_client #(0, SEED + 10, T0MIN, T0VAR, 3, N, ON0) ca0(clk_sys, go, a0, ar[0], awl[0], awh[0], ad0, aq0, abusy[0]);
mcd_client #(1, SEED + 20, T1MIN, T1VAR, 2, N, ON1) ca1(clk_sys, go, a1, ar[1], awl[1], awh[1], ad1, aq1, abusy[1]);
mcd_client #(2, SEED + 30, 2, 30, 6, N, ON2)        ca2(clk_sys, go, a2, ar[2], awl[2], awh[2], ad2, aq2, abusy[2]);
mcd_client #(0, SEED + 10, T0MIN, T0VAR, 3, N, ON0) cb0(clk_sys, go, b0, br[0], bwl[0], bwh[0], bd0, bq0, bbusy[0]);
mcd_client #(1, SEED + 20, T1MIN, T1VAR, 2, N, ON1) cb1(clk_sys, go, b1, br[1], bwl[1], bwh[1], bd1, bq1, bbusy[1]);
mcd_client #(2, SEED + 30, 2, 30, 6, N, ON2)        cb2(clk_sys, go, b2, br[2], bwl[2], bwh[2], bd2, bq2, bbusy[2]);

// quiesce now and then: no command while parked
integer cmd_parked = 0, nq = 0, qs = 77;
always @(posedge clk) if (parked && {bras, bcas, bwe} != 3'b111) cmd_parked = cmd_parked + 1;
initial if (QUIET) begin
	wait (go);
	forever begin
		repeat (2000 + $unsigned($random(qs)) % 3000) @(posedge clk);
		#(1234) quiesce = 1; wait (parked);
		repeat ($unsigned($random(qs)) % 400) @(posedge clk);
		#(777) quiesce = 0; nq = nq + 1;
		wait (!parked);
	end
end

integer fails = 0, i;
real ma0, ma1, mb0, mb1;
time tgo;
task line(input [8*3-1:0] nm, input integer n, input integer mn, input integer mx, input real s, input integer ch, input integer bad);
	$display("port %0s: %0d accesses, clk_sys per access min %0d max %0d mean %0.4f, %0d bytes checked, %0d wrong",
		nm, n, mn, mx, n ? s / n : 0.0, ch, bad);
endtask
initial begin
	#(1000000) init = 0;
	#((IL == 15) ? 420000000 : 40000000);
	@(posedge clk_sys) go = 1; tgo = $time;
	wait (ca0.done && ca1.done && ca2.done && cb0.done && cb1.done && cb2.done);
	repeat (50) @(posedge clk_sys);
	line("A0", ca0.n, ca0.minlat, ca0.maxlat, ca0.sum, ca0.checks, ca0.bad);
	line("B0", cb0.n, cb0.minlat, cb0.maxlat, cb0.sum, cb0.checks, cb0.bad);
	line("A1", ca1.n, ca1.minlat, ca1.maxlat, ca1.sum, ca1.checks, ca1.bad);
	line("B1", cb1.n, cb1.minlat, cb1.maxlat, cb1.sum, cb1.checks, cb1.bad);
	line("A2", ca2.n, ca2.minlat, ca2.maxlat, ca2.sum, ca2.checks, ca2.bad);
	line("B2", cb2.n, cb2.minlat, cb2.maxlat, cb2.sum, cb2.checks, cb2.bad);
	$write("hist A0"); for (i = 3; i < 16; i = i + 1) $write(" %0d:%0d", i, ca0.hist[i]); $write("\n");
	$write("hist B0"); for (i = 3; i < 16; i = i + 1) $write(" %0d:%0d", i, cb0.hist[i]); $write("\n");
	$write("hist A1"); for (i = 3; i < 16; i = i + 1) $write(" %0d:%0d", i, ca1.hist[i]); $write("\n");
	$write("hist B1"); for (i = 3; i < 16; i = i + 1) $write(" %0d:%0d", i, cb1.hist[i]); $write("\n");
	ma.report("A"); mb.report("B");
	$display("refresh: B %0d in %0d us (one per %0d ns; 7812 allowed)", mb.n_ref, ($time - tgo) / 1000000, ($time - tgo) / (mb.n_ref ? mb.n_ref : 1) / 1000);
	if (QUIET) $display("quiesce: %0d times, commands while parked %0d", nq, cmd_parked);
	ma0 = ca0.n ? ca0.sum / ca0.n : 0; mb0 = cb0.n ? cb0.sum / cb0.n : 0;
	ma1 = ca1.n ? ca1.sum / ca1.n : 0; mb1 = cb1.n ? cb1.sum / cb1.n : 0;
	if (cb0.bad || cb1.bad || cb2.bad) begin fails = fails + 1; $display("FAIL B read wrong data"); end
	if (ca0.bad || ca1.bad || ca2.bad) begin fails = fails + 1; $display("FAIL A read wrong data"); end
	if ((ON0 && cb0.checks == 0) || (ON1 && cb1.checks == 0)) begin fails = fails + 1; $display("FAIL nothing checked"); end
	if (mb.errors(0) != 0) begin fails = fails + 1; $display("FAIL B broke %0d timing rules", mb.errors(0)); end
	if (mb.n_ap != 0) begin fails = fails + 1; $display("FAIL B: %0d auto precharges, all are meant to be explicit", mb.n_ap); end
	if (mb.v_cl2 != 0 || mb.cl != 3) begin fails = fails + 1; $display("FAIL B is not at CL3"); end
	if (mb.n_ref_pre_mrs < 8) begin fails = fails + 1; $display("FAIL B: %0d refreshes before the mode register", mb.n_ref_pre_mrs); end
	if (mb.max_ref > 12000000 || ($time - tgo) / mb.n_ref > 7812000) begin fails = fails + 1; $display("FAIL B refreshes too rarely"); end
	if (cmd_parked) begin fails = fails + 1; $display("FAIL B commands while parked"); end
	if (!QUIET && (mb0 + mb1) * 1000 > (ma0 + ma1) * (1000 + SLACK)) begin fails = fails + 1; $display("FAIL B is slower than the DE10's text"); end
	if (!QUIET && (cb0.maxlat > ca0.maxlat || cb1.maxlat > ca1.maxlat)) begin fails = fails + 1; $display("FAIL B's longest access is longer"); end
	if (!QUIET && (cb0.minlat > ca0.minlat || cb1.minlat > ca1.minlat)) begin fails = fails + 1; $display("FAIL B's shortest access is longer"); end
	if (fails) $display("FAILED"); else $display("PASS");
	$finish(0);
end
initial begin #(64'd60_000_000_000); $display("FAILED: timeout"); $finish; end
endmodule
