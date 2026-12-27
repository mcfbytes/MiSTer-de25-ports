// SPDX-License-Identifier: GPL-3.0-or-later
// The region switch: de25/rtl/pll.sv, md_hold.sv and sdram_a5.sv as MegaDrive.sv joins them, the strict chip model on the
// switched SDRAM clock, and three users of the memory that never reset: a cartridge bus that stops when it is asked
// (the Z80's grant, then the 68000's, then what is left of its cycle), the SVP's fetches and a download, which go on asking.
`timescale 1ps/1ps
module md_clksw_tb;
parameter integer SWITCHES = 8, SEED = 1, VID_START = 1234;
parameter integer DEAF = 0;                 // 1: a machine that never gives up its bus: the switch is made at STOP_MAX
parameter integer DC = 0, DI = 2400;
defparam u.pll_vid.START = VID_START;

integer seed = SEED;
reg clk50 = 0;
initial forever #10000 clk50 = ~clk50;

reg  pal = 0;
wire clk_sys, clk, clk_sd, hold, hold_s, stopped, quiesce, parked, locked;
wire [7:0] status;
pll #(.STOP_MAX(23'd6000)) u(.refclk(1'b0), .permit_cal(1'b1), .refclk_ntsc(1'b0), .rst_ntsc(1'b0), .clk_fab(clk50), .rst(1'b0),
	.pal(pal), .stopped(stopped), .parked(parked), .hold(hold), .quiesce(quiesce), .outclk_0(clk_sys), .outclk_1(clk),
	.outclk_2(clk_sd), .locked(locked), .status(status));

// ---- the machine's side of MegaDrive.sv's pause: the 68000's request once the Z80 has granted
reg  oe = 0, lwr = 0, dma = 0, zreq = 0, req68 = 0, zack = 0, granted = 0, md_reset = 0;
integer zc = 0, gc = 0;
md_hold #(.QUIET(1023)) h(.clk(clk), .hold(hold), .hold_s(hold_s), .md_reset(md_reset), .bus_req(req68), .cart_dma(dma),
	.cart_oe(oe), .cart_lwr(lwr), .cart_uwr(1'b0), .stopped(stopped));
reg pause_req = 0;
always @(posedge clk) begin
	pause_req <= hold_s;
	if (pause_req & ~md_reset) begin zreq <= 1; if (zack & ~dma) req68 <= 1; end
	else begin zreq <= 0; req68 <= 0; end
	zc = zreq ? zc + 1 : 0; zack <= zc > 40;
	gc = req68 ? gc + 1 : 0; granted <= !DEAF && gc > 60;
end

// ---- the controller and its chip
reg  [24:1] a0 = 0, a1 = 0, a2 = 0;
reg  [15:0] d0 = 0, d1 = 0;
reg         w1 = 0, r0 = 0, r1 = 0, r2 = 0;
wire        k0, k1, k2;
wire [15:0] q0, q1, q2, dq, dqc;
wire [12:0] sa; wire [1:0] sba; wire dl, dh, cs, we, ras, cas;
sdram #(.INIT_WAIT(21600)) s(.SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_DQML(dl), .SDRAM_DQMH(dh), .SDRAM_BA(sba), .SDRAM_nCS(cs), .SDRAM_nWE(we),
	.SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CLK(), .SDRAM_CKE(), .init(~locked), .clk(clk), .clk_ph(clk_sd),
	.quiesce(quiesce), .parked(parked),
	.addr0(a0), .wrl0(1'b1), .wrh0(1'b1), .din0(d0), .dout0(q0), .req0(r0), .ack0(k0),
	.addr1(a1), .wrl1(w1), .wrh1(w1), .din1(d1), .dout1(q1), .req1(r1), .ack1(k1),
	.addr2(a2), .wrl2(1'b0), .wrh2(1'b0), .din2(16'd0), .dout2(q2), .req2(r2), .ack2(k2));
wire [12:0] ca; wire [1:0] cb; wire cdl, cdh, ccs, cwe, cras, ccas;
assign #(DC) {ca, cb, cdl, cdh, ccs, cwe, cras, ccas} = {sa, sba, dl, dh, cs, we, ras, cas};
assign #(DC) dqc = s.dq_oe ? s.dq_o : 16'hzzzz;
md_sdram_model #(.CL(3)) m(.clk(clk_sd), .cs_n(ccs), .ras_n(cras), .cas_n(ccas), .we_n(cwe), .ba(cb), .a(ca), .dqm({cdh, cdl}), .dq(dqc));
reg [15:0] dqb = 16'hzzzz;
always @(m.en, m.drv) dqb <= #(DI) m.en ? m.drv : 16'hzzzz;
assign dq = dqb;

// ---- traffic: port 1 reads and writes rows 0-3, port 0 writes rows 4-7, port 2 reads both and the untouched rest
reg [15:0] sh [0:4095];
function [24:1] addr(input integer x); addr = {2'b00, 4'b0000, x[11:9], 6'b000000, x[8:0]}; endfunction
integer i, x, bad = 0, reads = 0, writes = 0, fetches = 0, down = 0, live = 0, w, busy1 = 0, busy2 = 0, busy0 = 0;
integer x0 = 0, x1 = 0, x2 = 0, gap = 0, lat = 0, latmax = 0, lost = 0, late = 0;
initial for (i = 0; i < 4096; i = i + 1) begin
	sh[i] = i * 77; m.mem[m.fold(2'b00, addr(i) & 13'h1fff, addr(i) >> 13 & 9'h1ff)] = i * 77;
end
always @(posedge clk) if (live) begin
	// the cartridge bus: a cycle is started only by a master that owns the bus, and ends after its data
	if (busy1) begin
		lat = lat + 1; if (lat > latmax) latmax = lat;
		if (lat == 4000) lost = lost + 1;
		if (lat == 40 && !DEAF) begin late = late + 1; if (late < 4) $display("FAIL a cartridge cycle waited 40 clocks: the real bus does not wait"); end
		if (r1 == k1) begin
			busy1 = 0; oe <= 0; lwr <= 0; dma <= 0; gap = 3 + ($random(seed) & 31);
			if (w1) begin sh[x1] = d1; writes = writes + 1; end
			else begin reads = reads + 1; if (q1 !== sh[x1]) begin bad = bad + 1; if (bad < 9) $display("FAIL read %h: %h, want %h at %0t", x1, q1, sh[x1], $time); end end
		end
	end
	else if (gap > 0) gap = gap - 1;
	else if (!granted) begin
		w = $random(seed); x1 = w[10:0]; busy1 = 1; lat = 0; a1 <= addr(x1); w1 <= (w[13:11] == 0); d1 <= w[31:16]; r1 <= ~r1;
		oe <= (w[13:11] != 0); lwr <= (w[13:11] == 0); dma <= (w[15:14] == 0);
	end
end
always @(posedge clk_sys) if (live) begin
	if (busy2) begin if (r2 == k2) begin
		busy2 = 0; fetches = fetches + 1;
		if (q2 !== sh[x2]) begin bad = bad + 1; if (bad < 9) $display("FAIL fetch %h: %h, want %h at %0t", x2, q2, sh[x2], $time); end
	end end
	else begin x2 = 2048 + ($random(seed) & 1023); a2 <= addr(x2); r2 <= ~r2; busy2 = 1; end
	if (busy0) begin if (r0 == k0) begin busy0 = 0; sh[x0] = d0; down = down + 1; end end
	else if (($random(seed) & 7) == 0) begin x0 = 3072 + ($random(seed) & 1023); a0 <= addr(x0); d0 <= $random(seed); r0 <= ~r0; busy0 = 1; end
end

// ---- checks
integer moves = 0, selbad = 0, runts = 0, cmdp = 0, skew = 0, lockfall = 0;
time    t_hold = 0, hmax = 0;
always @(u.sel) if ($time > 0) begin
	moves = moves + 1;
	if (!(quiesce && parked && (stopped || DEAF))) begin selbad = selbad + 1; $display("FAIL select moved with stopped %b quiesce %b parked %b", stopped, quiesce, parked); end
end
always @(posedge hold) t_hold = $time;
always @(negedge hold) if ($time > 0 && $time - t_hold > hmax) hmax = $time - t_hold;
time e53 = 0, e107 = 0, esd = 0;
always @(clk_sys) begin if (e53 && $time - e53 < 9000) begin runts = runts + 1; $display("FAIL clk_sys phase of %0t ps at %0t", $time - e53, $time); end e53 = $time; end
always @(clk)     begin if (e107 && $time - e107 < 4500) begin runts = runts + 1; $display("FAIL clk_md phase of %0t ps at %0t", $time - e107, $time); end e107 = $time; end
always @(clk_sd)  begin if (esd && $time - esd < 4500) begin runts = runts + 1; $display("FAIL SDRAM clock phase of %0t ps at %0t", $time - esd, $time); end esd = $time; end
// clk_sys rises with clk_md; at a select the old clk_sys may give one more edge than the old clk_md (all is quiet then)
time r107 = 0; always @(posedge clk) r107 = $time;
always @(posedge clk_sys) begin #1; if (live && r107 != $time - 1) skew = skew + 1; end
always @(posedge clk) if (parked && !cs && {ras, cas, we} != 3'b111) cmdp = cmdp + 1;
always @(negedge locked) if (live) lockfall = lockfall + 1;

integer n;
time tp;
initial begin
	wait (s.ready); live = 1;
	#(100_000_000);
	m.nref = 0;
	for (n = 0; n < SWITCHES; n = n + 1) begin
		#($unsigned($random(seed)) % 5_000_000);
		m.gapcheck = 0; pal = ~pal;
		if (n % 4 == 3) begin #(200_000); pal = ~pal; #(3_000_000); pal = ~pal; end     // a second change while it switches
		wait (u.sel === pal && u.st == 0 && !hold);
		repeat (20) @(posedge clk);
		if (s.owed != 0) $display("FAIL refreshes still owed after the hold");
		m.nref = 0; m.gapcheck = 1;
		tp = $time; x = 0;
		repeat (1000) @(posedge clk);
		x = ($time - tp) / 1000;
		if (x < (pal ? 9390 : 9304) || x > (pal ? 9406 : 9320)) begin bad = bad + 1; $display("FAIL clk_md period %0d ps in %s", x, pal ? "PAL" : "NTSC"); end
		#(200_000_000);
	end
	$display("md_clksw: VID_START %0d DEAF %0d: %0d changes, %0d selects, longest hold %0t ps; port 1 %0d reads %0d writes, %0d fetches, %0d download words; %0d wrong, %0d late (at most %0d clocks), %0d lost, %0d runts, %0d in park, skew %0d, lock %0d, chip %0d",
		VID_START, DEAF, SWITCHES, moves, hmax, reads, writes, fetches, down, bad, late, latmax, lost, runts, cmdp, skew, lockfall, m.errors);
	if (bad == 0 && late == 0 && lost == 0 && runts == 0 && cmdp == 0 && skew <= moves && selbad == 0 && lockfall == 0 && m.errors == 0 && moves >= SWITCHES && reads > 500 * SWITCHES && fetches > 1000 * SWITCHES)
		$display("PASS md_clksw");
	else $display("FAILED md_clksw");
	$finish;
end
initial begin #(64'd60_000_000_000); $display("FAILED md_clksw: timeout (state %0d)", u.st); $finish; end
endmodule
