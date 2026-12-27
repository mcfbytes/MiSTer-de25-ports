// SPDX-License-Identifier: GPL-3.0-or-later
// A change of TV mode (de25/rtl/pll.sv, VIC20.sv's flops copied here, rtl/sdram.sv): the cartridge stays in the SDRAM, no
// clock makes a short pulse, the chip gets only NOPs while the clocks change, the DDR is asked for nothing, and a Megacart byte
// that comes from 28 clocks before the stop to 7 after it is written.
`timescale 1ps/1ps
module pll_model #(parameter integer T = 28194, parameter integer P = 10000, parameter integer START = 0)
(input rst, output reg o0, output reg o1, output reg o2, output reg locked);
	initial begin {o0, o1, o2, locked} = 0; wait(!rst); #(START);   // START after the wait, or it moves nothing
		fork
			forever begin o0 = 1; #(T/2) o0 = 0; #(T-T/2); end
			forever begin o1 = 1; #(T/4) o1 = 0; #(T/4); end
			begin #(P); forever begin o2 = 1; #(T/2) o2 = 0; #(T-T/2); end end
			begin #300000 locked = 1; end
		join
	end
endmodule
// periods that divide by four; 28194 and 30556 ps in the build
module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output locked);
	pll_model #(.T(28192), .P(10000)) m(rst, outclk_0, outclk_1, outclk_2, locked);
endmodule
module de25_pll_vid(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output locked);
	parameter integer START = 1234;
	pll_model #(.T(30556), .P(10000), .START(START)) m(rst, outclk_0, outclk_1, outclk_2, locked);
endmodule
// intelclkctrl's glitch-free selector as it is generated: three flops an input, the last on the falling edge
module core_clkmux(input inclk0x, input inclk1x, input clkselect, output outclk);
	reg [1:0] e0 = 0, e1 = 0, e2 = 0;
	wire q0 = ~clkselect & ~e2[1], q1 = clkselect & ~e2[0];
	always @(posedge inclk0x) begin e0[0] <= q0; e1[0] <= e0[0]; end
	always @(negedge inclk0x) e2[0] <= e1[0];
	always @(posedge inclk1x) begin e0[1] <= q1; e1[1] <= e0[1]; end
	always @(negedge inclk1x) e2[1] <= e1[1];
	assign outclk = (inclk0x & e2[0]) | (inclk1x & e2[1]);
endmodule

module tb;
	parameter integer NTSC_START = 1234, CHANGES = 21, BYTES = 36;   // BYTES even
	parameter integer OLD_INIT = 0;      // 1: the controller restarts at the unlock at once, which must fail
	defparam pll.pll_vid.START = NTSC_START;
	reg clk50 = 0; always #10000 clk50 = ~clk50;
	reg rst_ntsc = 1; initial #500000 rst_ntsc = 0;
	reg ntsc = 0; wire clk, vid, sdr, pll_locked, quiesce, parked, ready; reg ddr_idle = 0;
	pll pll(.refclk(clk50), .rst(1'b0), .refclk_ntsc(clk50), .rst_ntsc(rst_ntsc), .ntsc(ntsc), .parked(parked),
		.ddr_idle(ddr_idle), .quiesce(quiesce), .outclk_0(clk), .outclk_1(vid), .outclk_2(sdr), .locked(pll_locked), .status());
	// VIC20.sv's flops
	reg [1:0] lock_s = 0, quiesce_r = 0; reg tv_reset = 1;
	wire quiesce_s = quiesce_r[1];
	reg rd = 0, busy = 0;      // the tape reader: one read owed for a random time
	integer left = 0;
	always @(posedge clk) begin
		lock_s <= {lock_s[0], pll_locked}; quiesce_r <= {quiesce_r[0], quiesce}; tv_reset <= ~lock_s[1] | ~ready;
		rd <= 0;
		if (!busy && !rd && !quiesce_s && $random % 16 == 0) begin rd <= 1; busy <= 1; left <= $unsigned($random) % 60; end
		else if (busy) begin if (left == 0) busy <= 0; else left <= left - 1; end
		ddr_idle <= quiesce_s & ~(rd | busy);
	end

	reg [4:0] cnt = 0; always @(posedge clk) cnt <= tv_reset ? 5'd0 : cnt + 5'd1;
	wire p2 = cnt[4]; reg sel = 0, rw = 1; reg [24:0] addr = 0; reg [7:0] din = 0; wire [7:0] dout;
	// VIC20.sv's window for a downloaded byte, and sdram_stop
	reg dl = 0, iwr = 0; reg [24:0] iaddr = 0; reg [7:0] idata = 0; reg [4:0] mc_cnt = 0;
	wire mc_wait = (mc_cnt != 0), mc_dl = dl | mc_wait;
	always @(posedge clk) if (iwr) mc_cnt <= 5'd16; else if (mc_wait) mc_cnt <= mc_cnt - 5'd1;
	wire sdram_stop = OLD_INIT ? ~pll_locked : (~lock_s[1] & (parked | ~quiesce_s));
	wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire nCS, nWE, nRAS, nCAS, DQML, DQMH;
	sdram dut(.SDRAM_CLK(), .SDRAM_DQ(DQ), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA), .SDRAM_nCS(nCS),
		.SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(), .init(sdram_stop), .clk(clk), .clkref(mc_dl ? 1'b0 : p2),
		.din(mc_dl ? idata : din), .dout(dout), .addr(mc_dl ? iaddr : addr), .oe(~mc_dl & sel & p2 & rw),
		.we(mc_dl ? (mc_cnt > 8) : (sel & p2 & ~rw)), .clk_sdram(sdr), .quiesce(quiesce_s & ~mc_wait),
		.parked(parked), .ready(ready));
	// the pins, 3 ns out, 3.3 ns more on the clock, 1.5 ns back
	localparam DO = 3000, DC = 3300, DI = 1500;
	reg ck = 0; always @(sdr) ck <= #(DC) sdr;
	reg [12:0] A_p; reg [1:0] BA_p, M_p; reg [3:0] c_p = 4'hf; reg oe_p = 0; reg [15:0] o_p;
	always @(A, BA, DQMH, DQML, nCS, nRAS, nCAS, nWE) begin A_p <= #(DO) A; BA_p <= #(DO) BA; M_p <= #(DO) {DQMH, DQML};
		c_p <= #(DO) {nCS, nRAS, nCAS, nWE}; end
	always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
	wire [15:0] D_p = oe_p ? o_p : 16'hzzzz;
	vic20_sdram_model #(.T_AC(8000)) chip(.clk(ck), .cs_n(c_p[3]), .ras_n(c_p[2]), .cas_n(c_p[1]), .we_n(c_p[0]), .ba(BA_p),
		.a(A_p), .dqm(M_p), .dq(D_p));
	reg en_f = 0; reg [15:0] d_f; always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
	assign DQ = en_f ? d_f : 16'hzzzz;
	// neither the stop nor the start-up refreshes (about 0.5 ms; the DE10's relock is longer): watched in play only
	reg up = 0; always @(posedge clk) up <= ready & ~quiesce_s & ~tv_reset;
	always @(posedge ck) begin chip.gapcheck = up; if (!up) chip.t_ref = $time; end

	integer shorts = 0, moved = 0, notnop = 0, owed = 0, live = 0; time e0 = 0, e1 = 0, e2 = 0, tm = 0;
	always @(clk) begin if ($time > 2000000 && $time - e0 < 14000) shorts = shorts + 1; e0 = $time; end
	always @(sdr) begin if ($time > 2000000 && $time - e1 < 14000) shorts = shorts + 1; e1 = $time; end
	always @(vid) begin if ($time > 2000000 && $time - e2 < 7000) shorts = shorts + 1; e2 = $time; end
	reg [63:0] quiet = 0; always @(posedge clk50) quiet <= {quiet[62:0], 1'b1} & {64{c_p[2:0] == 3'b111}};
	always @(pll.sel) if ($time > 0) begin
		moved = moved + 1; tm = $time;
		if (!(&quiet[24:0])) notnop = notnop + 1;
		if (rd | busy) owed = owed + 1;
		if (!tv_reset) live = live + 1;
	end
	always @(posedge clk50) if (tm > 0 && $time - tm < 1000000 && c_p[2:0] != 3'b111) notnop = notnop + 1;

	reg [7:0] gold [0:511]; integer i, k, t, m, lost = 0, bad = 0, reads = 0, seed = 3; reg cutoff;
	function [24:0] place(input integer n); place = {n[1:0], 1'b0, 3'b000, n[8:2], 3'b010, 2'b00, n[5:0], n[6]}; endfunction
	// the CPU asks for nothing in its first cycles after a reset (vic20_clocks.vhd holds it for 4096 enables; three cycles here):
	// the controller joins the new phase in them, and an access in that slot is not taken
	reg [6:0] ran = 0; always @(posedge clk) ran <= (tv_reset || !up) ? 7'd0 : (ran < 96) ? ran + 7'd1 : ran;
	// one machine cycle; CUTOFF says a stop or a reset fell into it, and then its answer does not count
	task cycle(input w, input integer n, input [7:0] v); begin
		cutoff = 0; @(posedge clk); #1; while (tv_reset || !up || ran < 96 || cnt != 2) begin @(posedge clk); #1; end
		sel = 1; rw = ~w; addr = place(n); din = v;
		while (cnt != 31 && !tv_reset) begin @(posedge clk); #1; if (!up) cutoff = 1; end
		if (tv_reset) cutoff = 1;
		if (!w && !cutoff) begin reads = reads + 1; if (dout !== gold[n]) bad = bad + 1; end
		@(posedge clk); #1; sel = 0;
	end endtask
	initial begin
		wait (up);
		repeat (100) @(posedge clk);
		for (i = 0; i < 512; i = i + 1) begin gold[i] = $random(seed); cycle(1, i, gold[i]); end
		fork : both
			forever cycle(0, $unsigned($random(seed)) % 512, 0);
			for (t = 0; t < CHANGES; t = t + 1) begin #(1200000000 + $unsigned($random(seed)) % 1000000) ntsc = ~ntsc; end
		join_any
		disable both;
		#1200000000;
		for (i = 0; i < 512; i = i + 1) begin cycle(0, i, 0); if (cutoff) bad = bad + 1; end
		// one byte at each distance from the stop, which comes about five clocks after ntsc changes
		for (k = 0; k < BYTES; k = k + 1) begin
			@(posedge clk); #1 dl = 1; m = moved; repeat (40) @(posedge clk);
			fork
				begin repeat (k) @(posedge clk); ntsc = ~ntsc; end
				begin repeat (12) @(posedge clk); #1 iaddr = place(k); idata = ~gold[k]; iwr = 1; @(posedge clk); #1 iwr = 0; end
			join
			gold[k] = ~gold[k];
			wait (moved == m + 1); dl = 0; wait (up);
			t = bad; cycle(0, k, 0); if (cutoff) bad = bad + 1; if (bad != t) lost = lost + 1;
		end
		$display("NTSC PLL %0d ps late: %0d changes, %0d reads, wrong %0d, chip %0d, short pulses %0d, commands near a change %0d, DDR owed %0d, machine running %0d, bytes lost %0d",
			NTSC_START, moved, reads, bad, chip.errors, shorts, notnop, owed, live, lost);
		if (bad == 0 && chip.errors == 0 && shorts == 0 && notnop == 0 && owed == 0 && live == 0 && moved == CHANGES + BYTES && ntsc === 1'b1 && pll.sel && reads > 5000)
			$display("OK"); else $display("BAD");
		$finish;
	end
	initial begin #(64'd150000000000); $display("BAD: no end"); $finish; end
endmodule
