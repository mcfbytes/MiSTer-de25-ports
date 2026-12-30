// SPDX-License-Identifier: GPL-3.0-or-later
// The Saturn core's rate switch: de25/rtl/pll.sv and sat_clkmux4.sv on models of the four IOPLLs (sat_clksw.sh).
`timescale 1ps/1ps

module sat_clksw_tb;
integer errs = 0, i, n_sys = 0, n_ram = 0, n_sdr = 0, seed = 7, wt;
reg clk50 = 1'b0, br_run = 1'b0, run50 = 1'b0, rst_br = 1'b1, pal = 1'b0, dotsel = 1'b0, parked = 1'b0;
always #10000 if (run50) clk50 = ~clk50;
wire quiesce, c_sys, c_ram, c_sdr, locked;
wire [1:0] rate;
wire [7:0] status;
pll dut(.refclk(clk50), .refclk_br(clk50), .rst_br(rst_br), .pal(pal), .dotsel(dotsel), .parked(parked), .stop_at(1'b1), .quiesce(quiesce),
	.outclk_0(c_sys), .outclk_1(c_ram), .outclk_2(c_sdr), .rate(rate), .locked(locked), .status(status));

// a controller that parks some clk_ram cycles after quiesce
reg [1:0] q = 2'b11; reg [9:0] d = 10'd0; integer park_n = 90;
always @(posedge c_ram) begin
	q <= {q[0], quiesce};
	if (!q[1]) begin d <= 0; parked <= 1'b0; end else if (d < park_n) d <= d + 1'd1; else parked <= 1'b1;
end

// no pulse shorter than the fastest rate's half period, on any output
realtime e_sys = 0, e_ram = 0, e_sdr = 0, r_ram = 0;
localparam real HR = 4365.0, HS = 8730.0;
task bad(input [255:0] s); begin errs = errs + 1; if (errs < 20) $display("%0t FAIL %0s", $time, s); end endtask
always @(c_sys) if ($time > 0) begin if ($realtime - e_sys < HS - 5.0) bad("short clk_sys pulse"); e_sys = $realtime; end
always @(c_ram) if ($time > 0) begin if ($realtime - e_ram < HR - 5.0) bad("short clk_ram pulse"); e_ram = $realtime; end
always @(c_sdr) if ($time > 0) begin if ($realtime - e_sdr < HR - 5.0) bad("short SDRAM clock pulse"); e_sdr = $realtime; end
always @(posedge c_ram) begin r_ram = $realtime; n_ram = n_ram + 1; end
always @(posedge c_sdr) n_sdr = n_sdr + 1;
// clk_sys rises only with a rise of clk_ram, and never while the memories are quiet
always @(posedge c_sys) begin
	n_sys = n_sys + 1;
	#1 if ($realtime - r_ram > 2.0) bad("clk_sys not in phase with clk_ram");
	if (quiesce) bad("clk_sys runs while the memories are quiet");
end
always @(c_ram) if (!parked && dut.st == 3'd4 && $time > 100000000) bad("clk_ram stopped before the memories parked");
reg [1:0] sel_q = 2'd0;
always @(dut.sel) if (!(dut.off_sys && dut.off_ram && dut.off_sdr)) bad("the select moved under a running clock");

real f; integer a0, a1, a2; realtime t0;
real FR [0:3];
task check(input [1:0] w); begin
	{pal, dotsel} = w; #(200000);
	wt = 0; while ((rate != w || dut.st != 3'd1) && wt < 400) begin #100000; wt = wt + 1; end
	if (rate != w || dut.st != 3'd1) bad("the rate asked for was not reached");
	#500000 a0 = n_sys; a1 = n_ram; a2 = n_sdr; #20000000;
	f = (n_ram - a1) / 20.0;
	if (f < FR[w] - 0.1 || f > FR[w] + 0.1) bad("clk_ram at the wrong rate");
	if ((n_ram - a1) - 2*(n_sys - a0) > 2 || (n_ram - a1) - 2*(n_sys - a0) < -2) bad("clk_sys is not half of clk_ram");
	if ((n_ram - a1) - (n_sdr - a2) > 2 || (n_ram - a1) - (n_sdr - a2) < -2) bad("the SDRAM clock is not at clk_ram's rate");
end endtask

initial begin
	FR[0] = 107.5; FR[1] = 114.5455; FR[2] = 106.75; FR[3] = 113.75;
	#500000 rst_br = 1'b0; run50 = 1'b1;
	check(2'd0);
	for (i = 0; i < 60; i = i + 1) begin park_n = $urandom(seed) % 600; check($urandom(seed)); #($urandom(seed) % 50000); end
	// a request that changes while the switch moves
	for (i = 0; i < 40; i = i + 1) begin
		{pal, dotsel} = $urandom(seed); #($urandom(seed) % 6000000); {pal, dotsel} = $urandom(seed); #($urandom(seed) % 3000000);
		check($urandom(seed));
	end
	if (errs == 0) $display("PASS sat_clksw: 101 rate changes"); else $display("FAIL sat_clksw: %0d errors", errs);
	$finish(0);
end
endmodule
