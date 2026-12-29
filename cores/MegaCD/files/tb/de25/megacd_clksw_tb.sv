// SPDX-License-Identifier: GPL-3.0-or-later
// The region switch: de25/rtl/pll.sv with its selectors, de25/rtl/sdram_a5.sv on the strict chip model, and live
// traffic on all three ports while the region changes (tb/de25/megacd_clksw.sh).
`timescale 1ps/1ps
module megacd_clksw_tb;
parameter integer VID_START = 1234;     // the NTSC PLL's phase against the PAL one
parameter integer SWITCHES = 20;
parameter integer SEED = 1;
parameter integer FIRST_PAL = 0;        // the region the console asks for before it has a clock
defparam u.pll_vid.START = VID_START;

reg clk50 = 0;
initial begin #(1000000); forever #10000 clk50 = ~clk50; end     // its first edges are the release

reg  pal = FIRST_PAL;
wire clk_ram, clk_sys, clk_ph, quiesce, parked, locked;
pll u(.refclk(1'b0), .permit_cal(1'b1), .refclk_ntsc(1'b0), .rst_ntsc(1'b0), .clk_fab(clk50), .pal(pal),
	.parked(parked), .quiesce(quiesce), .outclk_0(clk_ram), .outclk_1(clk_sys), .outclk_2(clk_ph), .locked(locked));

wire [15:0] dq; wire [12:0] a; wire [1:0] ba; wire ml, mh, cs, we, ras, cas, ck;
wire [24:1] a0, a1, a2; wire [2:0] r, wl, wh, busy; wire [15:0] d0, d1, d2, q0, q1, q2;
sdram #(.INIT_LOG(10)) s(.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_BA(ba), .SDRAM_nCS(cs),
	.SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CLK(ck), .SDRAM_CKE(), .init(~locked), .clk(clk_ram),
	.clk_ph(clk_ph), .quiesce(quiesce), .parked(parked),
	.addr0(a0), .rd0(r[0]), .wrl0(wl[0]), .wrh0(wh[0]), .din0(d0), .dout0(q0), .busy0(busy[0]),
	.addr1(a1), .rd1(r[1]), .wrl1(wl[1]), .wrh1(wh[1]), .din1(d1), .dout1(q1), .busy1(busy[1]),
	.addr2(a2), .rd2(r[2]), .wrl2(wl[2]), .wrh2(wh[2]), .din2(d2), .dout2(q2), .busy2(busy[2]));
megacd_sdram_model #(.TCK(9312), .TAC(5500), .THZ(5500), .TPWR(0), .NO_TRAS_LOCKOUT(1), .XRET(4500), .SEED(3)) m(.clk(ck), .a(a), .ba(ba),
	.ncs(cs), .nras(ras), .ncas(cas), .nwe(we), .dqml(ml), .dqmh(mh), .dq(dq));
wire go = locked;
mcd_client #(0, SEED + 10, 6, 30, 3, 2000000000, 1) c0(clk_sys, go, a0, r[0], wl[0], wh[0], d0, q0, busy[0]);
mcd_client #(1, SEED + 20, 6, 30, 2, 2000000000, 1) c1(clk_sys, go, a1, r[1], wl[1], wh[1], d1, q1, busy[1]);
mcd_client #(2, SEED + 30, 2, 30, 6, 2000000000, 1) c2(clk_sys, go, a2, r[2], wl[2], wh[2], d2, q2, busy[2]);

integer fails = 0;
// no runt phase on any output, ever
integer runts = 0;
time e0 = 0, e1 = 0, e2 = 0;
always @(clk_ram) begin if (e0 != 0 && $time - e0 < 4600) runts = runts + 1; e0 = $time; end
always @(clk_sys) begin if (e1 != 0 && $time - e1 < 9200) runts = runts + 1; e1 = $time; end
always @(clk_ph)  begin if (e2 != 0 && $time - e2 < 4600) runts = runts + 1; e2 = $time; end
// clk_sys rises with clk_ram, except while quiesced: each selector changes over on its own
integer skew = 0;
always @(posedge clk_sys) #1 if (!quiesce && ($time - e0 != 1 || !clk_ram)) skew = skew + 1;
// commands
integer cmd_parked = 0, sel_live = 0, lock_falls = 0, moves = 0;
always @(posedge clk_ram) if (parked && {ras, cas, we} !== 3'b111 && $time > 2000000) cmd_parked = cmd_parked + 1;
always @(u.sel) begin moves = moves + 1; if (!parked || !quiesce) sel_live = sel_live + 1; end
always @(negedge locked) if ($time > 0) lock_falls = lock_falls + 1;
time gap = 0, tr = 0, sr_ = 0;
always @(posedge clk_ram) begin if (tr != 0 && $time - tr > gap && locked) gap = $time - tr; tr = $time; end

integer sw, seed = SEED, n0;
real f;
time t0, t1;
initial begin
	fork : w
		wait (locked);
		begin #(200000000); $display("FAIL never locked"); $display("FAILED"); $finish(0); end
	join_any
	disable w;
	#(20000000);
	for (sw = 0; sw < SWITCHES; sw = sw + 1) begin
		// from the clk_sys domain, as MegaCD.sv's region register; every fourth change is taken back at once
		@(posedge clk_sys) pal <= ~pal;
		if (sw % 4 == 3) begin repeat ($unsigned($random(seed)) % 60) @(posedge clk_sys); pal <= ~pal; end
		#(8000000 + $unsigned($random(seed)) % 20000000);
		if (u.sel !== ~pal || quiesce) begin fails = fails + 1; $display("FAIL switch %0d: sel %b pal %b quiesce %b", sw, u.sel, pal, quiesce); end
		@(posedge clk_ram) t0 = $time; repeat (100) @(posedge clk_ram); t1 = $time;
		if ((t1 - t0) != 100 * (pal ? 9398 : 9312)) begin fails = fails + 1; $display("FAIL switch %0d: clk_ram %0d ps", sw, (t1 - t0) / 100); end
		n0 = c0.n + c1.n + c2.n; #(2000000);
		if (c0.n + c1.n + c2.n - n0 < 5) begin fails = fails + 1; $display("FAIL switch %0d: traffic stopped", sw); end
	end
	m.report("chip");
	$display("%0d switches, %0d moves, %0d accesses, %0d bytes checked, longest clk_ram pause %0d ps, runts %0d, skew %0d",
		SWITCHES, moves, c0.n + c1.n + c2.n, c0.checks + c1.checks + c2.checks, gap, runts, skew);
	if (c0.bad || c1.bad || c2.bad) begin fails = fails + 1; $display("FAIL wrong data"); end
	if (c0.checks == 0 || c1.checks == 0) begin fails = fails + 1; $display("FAIL nothing checked"); end
	if (m.errors(0) != 0 || m.max_ref > 15000000) begin fails = fails + 1; $display("FAIL %0d SDRAM timing errors, longest refresh gap %0d ps", m.errors(0), m.max_ref); end
	if (m.n_mode != 1) begin fails = fails + 1; $display("FAIL the SDRAM was initialised %0d times", m.n_mode); end
	if (runts || skew) begin fails = fails + 1; $display("FAIL runt %0d or skewed %0d clocks", runts, skew); end
	if (cmd_parked || sel_live) begin fails = fails + 1; $display("FAIL commands while parked %0d, select moved unparked %0d", cmd_parked, sel_live); end
	if (lock_falls) begin fails = fails + 1; $display("FAIL locked fell"); end
	if (gap > 400000) begin fails = fails + 1; $display("FAIL the clock paused %0d ps", gap); end
	if (fails) $display("FAILED megacd_clksw"); else $display("PASS megacd_clksw");
	$finish(0);
end
endmodule
