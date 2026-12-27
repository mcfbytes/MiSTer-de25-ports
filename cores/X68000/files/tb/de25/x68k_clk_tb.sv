// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/x68k_clk.sh: the scan-out clock's selector (de25/rtl/x68k_video_clock_a5.sv) beside upstream's module, on one
// stream of modes and lost locks. The PLLs and the selector's IP are models: this shows the text's order, not the silicon.
`timescale 1ns/1ps
module gate4(input wire [3:0] c, input wire [1:0] s, input wire ena, output wire o);   // glitch-free: one gate opens after the others
reg [3:0] g1 = 0, g2 = 0;
genvar i;
generate for (i = 0; i < 4; i = i + 1) begin : g
	always @(posedge c[i]) g1[i] <= ena && s == i && (g2 & ~(4'd1 << i)) == 0;
	always @(negedge c[i]) g2[i] <= g1[i];
end endgenerate
assign o = |(c & g2);
endmodule
module de25_clkmux4(input wire inclk0x, inclk1x, inclk2x, inclk3x, input wire [1:0] clkselect, input wire ena, output wire outclk);
gate4 m({inclk3x, inclk2x, inclk1x, inclk0x}, clkselect, ena, outclk);
endmodule
module de25_pll_vid(input wire refclk, rst, permit_cal, output wire outclk_0, outclk_1, locked);
assign outclk_0 = x68k_clk_tb.c15 & x68k_clk_tb.on[0], outclk_1 = x68k_clk_tb.c768 & x68k_clk_tb.on[0], locked = permit_cal & ~rst & x68k_clk_tb.lk[0];
endmodule
module de25_pll_vid_alt(input wire refclk, rst, output wire outclk_0, locked);
assign outclk_0 = x68k_clk_tb.c31 & x68k_clk_tb.on[1], locked = ~rst & x68k_clk_tb.lk[1];
endmodule
module de25_pll_vid_alt2(input wire refclk, rst, output wire outclk_0, locked);
assign outclk_0 = x68k_clk_tb.c60 & x68k_clk_tb.on[2], locked = ~rst & x68k_clk_tb.lk[2];
endmodule
// upstream's PLL and its reconfiguration port: the lock goes for a while after a START
module pll_native(input refclk, rst, output outclk_0, locked, input [63:0] reconfig_to_pll, output [63:0] reconfig_from_pll);
assign outclk_0 = 0, locked = ~rst & (&x68k_clk_tb.lk) & x68k_clk_tb.up_busy == 0, reconfig_from_pll = 0;
endmodule
module pll_cfg(input mgmt_clk, mgmt_reset, mgmt_read, output [31:0] mgmt_readdata, output mgmt_waitrequest, input [5:0] mgmt_address,
	input mgmt_write, input [31:0] mgmt_writedata, output [63:0] reconfig_to_pll, input [63:0] reconfig_from_pll);
assign mgmt_readdata = 0, mgmt_waitrequest = 0, reconfig_to_pll = 0;
always @(posedge mgmt_clk) if (mgmt_write && mgmt_address == 2) x68k_clk_tb.up_busy = 200; else if (x68k_clk_tb.up_busy > 0) x68k_clk_tb.up_busy = x68k_clk_tb.up_busy - 1;
endmodule

module x68k_clk_tb;
parameter N = 200, SEED = 1;
reg c31 = 0, c15 = 0, c768 = 0, c60 = 0, clk = 0, c50 = 0;
always #7.189 c31 = ~c31;     // half periods of 69.551282, 38.866397, 50.349650 and 75.25 MHz
always #12.865 c15 = ~c15;
always #9.931 c768 = ~c768;
always #6.645 c60 = ~c60;
always #12.5 clk = ~clk;
always #10 c50 = ~c50;
reg  [2:0] lk = 0, on = 0;       // a PLL gives its clock from its first lock on
always @* on = on | lk;
integer    up_busy = 0, s = SEED;
reg        rstn = 0, v60 = 0;
reg  [3:0] mode = 0;
wire       vclk, rdy, urdy, uclk;
wire [3:0] am, uam;
x68k_video_clock dut(.refclk(c50), .refrst(1'b0), .clk_fab(c50), .casc_ref(c50), .casc_rst(1'b0), .casc_permit(1'b1), .mgmt_clk(clk),
	.reset_n(rstn), .mode(mode), .v60(v60), .clk_video(vclk), .ready(rdy), .active_mode(am));
up_video_clock up(.refclk(c50), .mgmt_clk(clk), .reset_n(rstn), .mode(mode), .v60(v60), .clk_video(uclk), .ready(urdy), .active_mode(uam));

integer bad = 0, checks = 0, sw = 0, drops = 0, n, k, e, same;
realtime tr = 0, tf = 0, t0;
task fail(input [48*8-1:0] m); begin bad = bad + 1; if (bad < 9) $display("DIFF %0t %0s", $time, m); end endtask
// no pulse shorter than half the fastest clock's period
always @(posedge vclk) begin if (tf > 0 && $realtime - tf < 6.6) fail("a short low pulse on clk_video"); tr = $realtime; end
always @(negedge vclk) begin if (tr > 0 && $realtime - tr < 6.6) fail("a short high pulse on clk_video"); tf = $realtime; end
// the select changes with every PLL locked and ready low
reg [1:0] sel_l = 0;
always @(dut.target) if (rstn) begin sw = sw + 1; #1; if (rdy) fail("the select changes with ready high"); if (lk != 7) fail("the select changes without a lock"); end
// ready: never for another mode than the one asked for, never without a lock
always @(posedge clk) begin
	same = (rstn && dut.request == dut.applied) ? same + 1 : 0;
	if (rdy && same < 1 && rstn) begin @(negedge clk) if (rdy) fail("ready while another mode is asked for"); end
end
integer nolock = 0;
always @(negedge clk) begin nolock = lk != 7 ? nolock + 1 : 0; if (rdy && nolock > 3) fail("ready without a lock"); end

function real period(input [1:0] f); period = f == 0 ? 14.378 : f == 1 ? 25.73 : f == 2 ? 19.862 : 13.29; endfunction
initial begin
	#3000 rstn = 1; #5000 lk[1] = 1; #7000 lk[2] = 1; #9000 if (vclk === 1'bx || rdy) fail("ready before the locks"); lk[0] = 1;
	for (n = 0; n < N; n = n + 1) begin
		e = $random(s); e = e >> 8;
		@(posedge clk); #1 {v60, mode} = e[4:0];
		if (e[6:5] == 0) for (k = 0; k < 5; k = k + 1) begin repeat (1 + e[11:7]) @(posedge clk); #1 {v60, mode} = $random(s) >>> 9; end   // too short to count
		if (e[14:12] == 0) begin repeat (e[18:15] * 40) @(posedge clk); #3 lk[e[20:19] % 3] = 0; drops = drops + 1; repeat (50) @(posedge clk); #3 lk = 7; end
		repeat (100) @(posedge clk);         // longer than the 64 clocks a mode must stand
		k = 0; while (!(rdy && urdy) && k < 30000) begin @(posedge clk); #1 k = k + 1; end
		repeat (80) @(posedge clk);
		checks = checks + 1;
		if (!rdy || !urdy) fail("not ready");
		if (am !== mode || uam !== mode) fail("active_mode is not the mode asked for");
		if (dut.target !== up.target) fail("another rate than upstream's");
		@(posedge vclk) t0 = $realtime; repeat (100) @(posedge vclk);
		if (($realtime - t0) / 100 - period(up.target) > 0.01 || period(up.target) - ($realtime - t0) / 100 > 0.01) fail("clk_video has another period");
		if (e[23:21] == 0) begin #3 rstn = 0; repeat (20) @(posedge clk); if (rdy) fail("ready in reset"); #3 rstn = 1; end
	end
	$display("%0s: x68k_clk, seed %0d, %0d modes, %0d switches, %0d lost locks, %0d failures", bad == 0 && sw > N / 4 && drops > 0 ? "PASS" : "FAIL", SEED, checks, sw, drops, bad);
	$finish;
end
initial #(N * 1200000.0 + 1000000.0) begin $display("FAIL: x68k_clk, no end"); $finish; end
endmodule
