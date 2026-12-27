// SPDX-License-Identifier: GPL-3.0-or-later
// The change of region (de25/rtl/pll.sv): NTSC to PAL in the middle of a download, as an A78 header's byte 57 asks, and
// back and forth while a game reads. The SDRAM must keep every byte, and no clock may make a short pulse.
`timescale 1ps/1ps
// an IOPLL: four outputs from one VCO, S ps for clk_sys, the SDRAM clock P ps late
module pll_model #(parameter integer S = 69840, parameter integer P = 13000, parameter integer START = 0)
(input rst, output reg o0, output reg o1, output reg o2, output reg o3, output reg locked);
	integer n = 0;
	initial begin {o0, o1, o2, o3, locked} = 0; #(START); wait(!rst);
		fork
			forever begin o0 = 1; #(S/2) o0 = 0; #(S-S/2); end
			forever begin o1 = 1; #(S/8) o1 = 0; #(S/4-S/8); end
			forever begin o2 = 1; #(S/10) o2 = 0; #(S/5-S/10); end
			begin #(P); forever begin o3 = 1; #(S/8) o3 = 0; #(S/4-S/8); end end
			begin #300000 locked = 1; end
		join
	end
endmodule
module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output outclk_3, output locked);
	pll_model #(.S(69840), .START(0)) m(rst, outclk_0, outclk_1, outclk_2, outclk_3, locked);
endmodule
module de25_pll_vid(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output outclk_3, output locked);
	parameter integer START = 1234;
	pll_model #(.S(70480), .START(START)) m(rst, outclk_0, outclk_1, outclk_2, outclk_3, locked);
endmodule
// intelclkctrl's glitch-free selector as it is generated: three flops an input, the last on the falling edge
module a78_clkmux(input inclk0x, input inclk1x, input clkselect, output outclk);
	reg [1:0] e0 = 0, e1 = 0, e2 = 0;
	wire q0 = ~clkselect & ~e2[1], q1 = clkselect & ~e2[0];
	always @(posedge inclk0x) begin e0[0] <= q0; e1[0] <= e0[0]; end
	always @(negedge inclk0x) e2[0] <= e1[0];
	always @(posedge inclk1x) begin e0[1] <= q1; e1[1] <= e0[1]; end
	always @(negedge inclk1x) e2[1] <= e1[1];
	assign outclk = (inclk0x & e2[0]) | (inclk1x & e2[1]);
endmodule

module tb;
	parameter integer PAL_START = 1234;
	defparam pll.pll_vid.START = PAL_START;
	reg clk50 = 0; always #10000 clk50 = ~clk50;
	reg pal = 0; wire clk_sys, clk_vid, clk_arm, clk_ph, switching, locked, idle, cart_busy;
	reg downloading = 0, wr = 0, rd = 0; reg [24:0] ad = 0; reg [7:0] din = 0; wire [7:0] q;
	pll pll(.refclk(clk50),.rst(1'b0),.pal(pal),.quiet(idle & ~cart_busy & ~wr),.outclk_0(clk_sys),.outclk_1(clk_vid),
		.outclk_2(clk_arm),.outclk_3(clk_ph),.busy(switching),.locked(locked),.status());
	// Atari7800.sv's text around the PLL
	reg [1:0] busy_s = 3, busy_v = 3; reg ioctl_wait = 0, reset = 1, tick = 0;
	always @(posedge clk_sys) begin busy_s <= {busy_s[0], switching | ~locked}; reset <= downloading | busy_s[1]; tick <= ~tick; end
	always @(posedge clk_vid) begin busy_v <= {busy_v[0], switching}; ioctl_wait <= downloading && (cart_busy || busy_v[1]); end
	wire slot = reset & (downloading | busy_s[1]) & ~downloading & ~busy_s[1] & tick;

	wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire nwe, nras, ncas, cx;
	sdram dut(.ln_en(1'b0),.ln_stop(1'b0),.quiet(1'b0),.ln_req(1'b0),.ln_addr(18'd0),.ln_ord(6'o21),.ln_tog(),.ln_w0(),.ln_w1(),.SDRAM_DQ(DQ),.SDRAM_A(A),.SDRAM_BA(BA),.SDRAM_nWE(nwe),.SDRAM_nRAS(nras),.SDRAM_nCAS(ncas),.SDRAM_CLK(cx),
		.SDRAM_DQML(),.SDRAM_DQMH(),.SDRAM_nCS(),.SDRAM_CKE(),.init(~locked),.clk(clk_vid),.clk_ph(clk_ph),.ref_slot(slot),.ref_any(downloading & ~busy_v[1]),.idle(idle),
		.ch0_addr(ad),.ch0_rd(rd & ~downloading & ~reset),.ch0_wr(wr & downloading),.ch0_din(din),.ch0_dout(q),.ch0_busy(cart_busy));
	wire cx_p; wire [2:0] c_p; wire [12:0] A_p; wire [1:0] BA_p; wire [15:0] D_p, dqo_p; reg oe_p = 0;
	assign #3000 cx_p = cx; assign #3000 c_p = {nras,ncas,nwe}; assign #3000 A_p = A; assign #3000 BA_p = BA;
	assign #3000 dqo_p = dut.dq_out; always @(dut.dq_oe) oe_p <= #3000 dut.dq_oe;
	assign D_p = oe_p ? dqo_p : 16'hzzzz;
	wire [31:0] viol, refs; chip u1(.sck(cx_p),.cmd(c_p),.A(A_p),.BA(BA_p),.DQ(D_p),.viol(viol),.refs(refs));
	wire [15:0] back; assign #2000 back = D_p; assign DQ = dut.dq_oe ? 16'hzzzz : back;

	// shortest high and low time of each clock
	integer shorts = 0;
	real e0 = 0, e1 = 0, e2 = 0, e3 = 0;
	always @(clk_sys) begin if ($realtime > 2e6 && $realtime - e0 < 34900) shorts = shorts + 1; e0 = $realtime; end
	always @(clk_vid) begin if ($realtime > 2e6 && $realtime - e1 < 8700) shorts = shorts + 1; e1 = $realtime; end
	always @(clk_arm) begin if ($realtime > 2e6 && $realtime - e2 < 6900) shorts = shorts + 1; e2 = $realtime; end
	always @(clk_ph)  begin if ($realtime > 2e6 && $realtime - e3 < 8700) shorts = shorts + 1; e3 = $realtime; end

	// the cartridge RAM's phase counter must find the shared edge again after a change
	wire [2:0] phase; a78_arm_phase ph(.clk_sys(clk_sys),.clk_arm(clk_arm),.phase(phase));
	integer lost = 0; reg [2:0] pq; always @(negedge clk_arm) pq = phase;
	always @(posedge clk_sys) if (!busy_s[1] && locked && $realtime > 5e6 && pq != 4) lost = lost + 1;

	reg [7:0] exp [0:4095]; reg [31:0] s = 1; integer k, bad = 0, sw = 0, r, t; real tb0, tmax = 0;
	function [24:0] addr(input [11:0] i); addr = {i[11:10], 5'd0, i[9:4], 8'd0, i[3:0]}; endfunction
	always @(posedge switching) begin sw = sw + 1; tb0 = $realtime; end
	always @(negedge switching) if ($realtime - tb0 > tmax) tmax = $realtime - tb0;
	reg reading = 0; reg [11:0] cur;
	always begin : console
		@(posedge clk_sys); #200;
		if (reading && !reset) begin s = s*1103515245 + 12345; cur = s[27:16]; ad = addr(cur); rd = 1; @(posedge clk_sys); #200; rd = 0;
			repeat(2) @(posedge clk_sys); if (!reset && !busy_s[1] && !switching) begin r = r + 1; if (q !== exp[cur]) bad = bad + 1; end end
	end
	initial begin
		r = 0; wait(locked); #230000000; if (!idle) bad = bad + 1;
		@(posedge clk_sys); #200; downloading = 1;
		// the host's player: a byte each 5 clk_sys, and none while the wait is up
		for (k = 0; k < 4096; k = k + 1) begin s = s*1103515245 + 12345; exp[k] = s[23:16];
			while (ioctl_wait) @(posedge clk_sys); #200; ad = addr(k); din = exp[k]; wr = 1;
			@(posedge clk_sys); #200; wr = 0; if (k == 57) pal = 1; repeat(4) @(posedge clk_sys); end
		repeat(8) @(posedge clk_sys); downloading = 0; repeat(8) @(posedge clk_sys);
		if (!pll.sel) begin bad = bad + 1; $display("the region did not change"); end
		for (k = 0; k < 4096; k = k + 1) begin @(posedge clk_sys); #200; ad = addr(k); rd = 1; @(posedge clk_sys); #200; rd = 0; repeat(2) @(posedge clk_sys);
			if (q !== exp[k]) bad = bad + 1; end
		reading = 1;
		for (t = 0; t < 40; t = t + 1) begin s = s*69069 + 7; #(20000000 + s[23:4]); pal = ~pal; end
		#40000000; reading = 0; #1000000;
		for (k = 0; k < 4096; k = k + 1) begin @(posedge clk_sys); #200; ad = addr(k); rd = 1; @(posedge clk_sys); #200; rd = 0; repeat(2) @(posedge clk_sys);
			if (q !== exp[k]) bad = bad + 1; end
		$display("PAL PLL %0d ps late: %0d changes, longest %0.1f us, wrong bytes %0d (%0d reads), chip violations %0d, short pulses %0d, phase lost %0d",
			PAL_START, sw, tmax/1e6, bad, r, viol, shorts, lost);
		if (bad == 0 && viol == 0 && shorts == 0 && lost == 0 && sw == 41 && r > 1000) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule
