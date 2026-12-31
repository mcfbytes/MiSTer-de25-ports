// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/pll.sv on stand-ins (irem_clk_models.sv): random wishes for a rate, a controller that parks late, selectors that move apart.
`timescale 1ps/1ps
module irem_clksw_tb;
parameter integer DS = 0, LATE = 0;                   // LATE: the 60 Hz PLL has no lock for the first LATE us
// PLL_REFCLK runs from user mode, CLK_50M from the fabric's release, later
reg clkbr = 0; always #10000 clkbr = !clkbr;
reg clk50 = 0; initial begin #2000000; forever #10000 clk50 = !clk50; end
reg rst = 1; initial #300000 rst = 0;
reg [1:0] want = 0; reg parked = 0; wire hold, locked; wire [1:0] now; wire c96, c32, csd;
pll dut(.refclk(clk50), .refclk_u(clkbr), .rst_u(rst), .want(want), .parked(parked), .hold(hold), .now(now), .outclk_0(c96), .outclk_1(c32), .outclk_2(csd), .locked(locked));
defparam dut.in_96.DSEL = DS, dut.out_96.DSEL = 2 * DS, dut.out_32.DSEL = DS / 2, dut.in_sd.DSEL = 3 * DS;
integer fails = 0, moves = 0, done = 0, i;
task bad(input [8*48:1] s); begin fails = fails + 1; if (fails < 10) $display("FAIL %0s at %0t", s, $time); end endtask
// a controller of the 96 MHz clock: parks some clocks after hold, leaves after it
reg [1:0] h = 0; integer w = 0;
always @(posedge c96) begin
	h <= {h[0], hold};
	if (!h[1]) begin parked <= 0; w = $urandom % 300; end else if (w > 0) w = w - 1; else parked <= 1;
end
// no pulse shorter than the fastest rate's; no gap but while the controller is parked
`define WATCH(C, M, G) time r``C = 0, f``C = 0; integer h``C = 0; \
always @(posedge C) begin if (f``C > 0 && $time - f``C < M - 2) bad("a short low"); if (h``C > 3 && !parked && $time - f``C > G) bad("a gap while the SDRAM works"); r``C = $time; h``C = h``C + 1; end \
always @(negedge C) begin if (r``C > 0 && $time - r``C < M - 2) bad("a short high"); f``C = $time; end
`WATCH(c96, 4776, 5300)
`WATCH(c32, 14328, 15700)
`WATCH(csd, 4776, 5300)
always @(now) if ($time > 1000000) begin moves = moves + 1; if (!hold || !parked) bad("the rate moved without hold and parked"); end
// at rest: the periods, the edges of the pair together, the SDRAM pin at its phase
integer t96, t32, tph, k; time e, e32;
task measure(input [1:0] r); begin
	@(posedge c32) e32 = $time; #1 if ($time - rc96 > 2) bad("the 96 and 32 MHz edges are apart");
	@(posedge c96) e = $time; for (k = 0; k < 30; k = k + 1) @(posedge c96); t96 = ($time - e) / 60;
	@(posedge c32) e32 = $time; for (k = 0; k < 10; k = k + 1) @(posedge c32); t32 = ($time - e32) / 60;
	@(posedge csd) tph = $time - rc96;
	i = r == 0 ? 5208 : r == 1 ? 5027 : 4776;
	if (t96 != i || t32 != i) bad("the wrong rate");
	if (tph != (r == 0 ? 7292 : r == 1 ? 7050 : 6550)) bad("the SDRAM clock's phase");
end endtask
always @(negedge locked) if ($time > 0) bad("locked fell");
integer n; time t0, worst = 0;
initial begin
	#1 if (LATE > 0) force dut.lc = 0;
	wait (locked); if ($time < 100_000_000) bad("the SDRAM's start before 100 us of clock");
	if (LATE > 0) begin
		want = 2; #(20_000_000); if (now != 0 || hold) bad("a move to a PLL without lock");
		measure(0); release dut.lc;
	end
	for (n = 0; n < 60; n = n + 1) begin
		@(posedge c32) want = (n < 7) ? (n * 2) % 3 : $urandom % 4; t0 = $time;
		if (n % 5 == 4) begin #($urandom % 3_000_000); @(posedge c32) want = $urandom % 3; end        // another wish during the change
		#(1_000_000); while (hold || now != (want == 3 ? 2'd0 : want)) begin #(20000); if ($time - t0 > 100_000_000) begin bad("a change does not end"); $display("now %0d want %0d", now, want); $finish; end end
		if ($time - t0 > worst) worst = $time - t0;
		#(500_000) measure(now);
	end
	if (moves < 40) bad("too few changes");
	if (fails == 0) $display("PASS irem_clksw: %0d moves, a change takes at most %0d ns", moves, worst / 1000); else $display("FAIL irem_clksw: %0d", fails);
	$finish;
end
endmodule
