// SPDX-License-Identifier: GPL-3.0-or-later
// A change of region (de25/rtl/pll.sv, intv.sv's reset flops, cart.vhd's start-up sequence and rtl/intv/sdram.sv): the
// cartridge stays in the SDRAM, no clock makes a short pulse, and the chip sees only NOPs while the clocks change.
`timescale 1ps/1ps
module pll_model #(parameter integer T = 23280, parameter integer P = 18600, parameter integer START = 0)
(input rst, output reg o0, output reg o1, output reg locked);
	initial begin {o0, o1, locked} = 0; #(START); wait(!rst);
		fork
			forever begin o0 = 1; #(T/2) o0 = 0; #(T-T/2); end
			begin #(P); forever begin o1 = 1; #(T/2) o1 = 0; #(T-T/2); end end
			begin #300000 locked = 1; end
		join
	end
endmodule
module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output locked);
	pll_model #(.T(23280), .P(18600)) m(rst, outclk_0, outclk_1, locked);
endmodule
module de25_pll_vid(input refclk, input rst, output outclk_0, output outclk_1, output locked);
	parameter integer START = 1234;
	pll_model #(.T(20834), .P(16200), .START(START)) m(rst, outclk_0, outclk_1, locked);
endmodule
// intelclkctrl's glitch-free selector as it is generated: three flops an input, the last on the falling edge
module intv_clkmux(input inclk0x, input inclk1x, input clkselect, output outclk);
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
	reg rst_pal = 1; initial #500000 rst_pal = 0;
	reg pal = 0; wire clk, sdr, pll_locked;
	pll pll(.refclk(clk50), .rst(1'b0), .refclk_pal(clk50), .rst_pal(rst_pal), .pal(pal), .outclk_0(clk), .outclk_1(sdr),
		.locked(pll_locked), .status());
	// intv.sv's flops
	reg poreset = 1; reg [1:0] lk = 0;
	always @(posedge clk) begin lk <= {lk[0], pll_locked}; poreset <= !lk[1]; end

	wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire nCS, nWE, nRAS, nCAS, DQML, DQMH, ready; wire [15:0] dout;
	reg sd_init = 0, rd = 0, wr = 0; reg [24:0] addr = 0; reg [15:0] din = 0;
	sdram dut(.init(sd_init), .clk(clk), .SDRAM_DQ(DQ), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA),
		.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(), .SDRAM_CLK(), .wtbt(2'b11),
		.addr(addr), .dout(dout), .din(din), .wr(wr), .rd(rd), .ready(ready));
	// cart_a5.vhd's sDINIT..sDINIT4
	reg [2:0] cs = 0; wire up = cs == 4;
	always @(posedge clk) begin
		case (cs)
			0: begin cs <= 1; sd_init <= 0; end
			1: begin cs <= 2; sd_init <= 1; end
			2: if (!ready) cs <= 3;
			3: begin if (ready) cs <= 4; sd_init <= 0; end
			default: ;
		endcase
		if (poreset) begin cs <= 0; sd_init <= 1; end
	end
	// the pins, 3 ns out, 3.3 ns more on the clock, 1.5 ns back
	localparam DO = 3000, DC = 3300, DI = 1500;
	reg ck = 0; always @(sdr) ck <= #(DC) sdr;
	reg [12:0] A_p; reg [1:0] BA_p, M_p; reg [3:0] c_p = 4'hf; reg oe_p = 0; reg [15:0] o_p;
	always @(A, BA, DQMH, DQML, nCS, nRAS, nCAS, nWE) begin A_p <= #(DO) A; BA_p <= #(DO) BA; M_p <= #(DO) {DQMH, DQML};
		c_p <= #(DO) {nCS, nRAS, nCAS, nWE}; end
	always @(dut.SDRAM_QE, dut.SDRAM_Q) begin oe_p <= #(DO) dut.SDRAM_QE; o_p <= #(DO) dut.SDRAM_Q; end
	wire [15:0] D_p = oe_p ? o_p : 16'hzzzz;
	intv_sdram_model #(.T_AC(8000)) chip(.clk(ck), .cs_n(c_p[3]), .ras_n(c_p[2]), .cas_n(c_p[1]), .we_n(c_p[0]), .ba(BA_p),
		.a(A_p), .dqm(M_p), .dq(D_p));
	reg en_f = 0; reg [15:0] d_f; always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
	assign DQ = en_f ? d_f : 16'hzzzz;
	// the start-up wait has no refresh, on either board; the gap is watched while the controller is up
	always @(posedge ck) chip.gapcheck = up;

	integer shorts = 0, moved = 0, notnop = 0; time e0 = 0, e1 = 0, tm = 0;
	always @(clk) begin if ($time > 2000000 && $time - e0 < 10400) shorts = shorts + 1; e0 = $time; end
	always @(sdr) begin if ($time > 2000000 && $time - e1 < 10400) shorts = shorts + 1; e1 = $time; end
	always @(pll.sel) if ($time > 0) begin moved = moved + 1; tm = $time; end
	// 1 us on each side of the select's move, no command on the pins
	reg [63:0] quiet = 0; always @(posedge clk50) quiet <= {quiet[62:0], 1'b1} & {64{c_p[2:0] == 3'b111}};
	always @(pll.sel) if ($time > 0 && !(&quiet[49:0])) notnop = notnop + 1;
	always @(posedge clk50) if (tm > 0 && $time - tm < 1000000 && c_p[2:0] != 3'b111) notnop = notnop + 1;

	reg [15:0] gold [0:511]; integer i, k, t, bad = 0, reads = 0, seed = 3; reg cut;
	function [24:0] place(input integer n); place = {n[1:0], n[8:2], 2'b01, 4'b0000, n[8:0], 1'b0}; endfunction
	// one request; CUT says a reset fell into it, and then its answer does not count
	task go(input w, input [24:0] ad, input [15:0] v); begin
		cut = 0; @(posedge clk); #1; while (!up || poreset) begin @(posedge clk); #1; end
		addr = ad; din = v; wr = w; rd = ~w; @(posedge clk); #1; wr = 0; rd = 0; @(posedge clk); #1;
		while (!ready && !poreset) begin @(posedge clk); #1; end
		if (poreset || !up) cut = 1;
	end endtask
	initial begin
		wait (up);
		for (i = 0; i < 512; i = i + 1) begin gold[i] = $random(seed); go(1, place(i), gold[i]); end
		fork : both
			forever begin k = $unsigned($random(seed)) % 512; go(0, place(k), 0);
				if (!cut) begin reads = reads + 1; if (dout !== gold[k]) bad = bad + 1; end
				repeat ($unsigned($random(seed)) % 30) @(posedge clk); end
			for (t = 0; t < 21; t = t + 1) begin #(600000000 + $unsigned($random(seed)) % 1000000) pal = ~pal; end
		join_any
		disable both;
		#600000000;
		for (i = 0; i < 512; i = i + 1) begin go(0, place(i), 0); if (cut || dout !== gold[i]) bad = bad + 1; end
		$display("PAL PLL %0d ps late: %0d changes, %0d reads, wrong %0d, chip %0d, short pulses %0d, commands near a change %0d",
			PAL_START, moved, reads, bad, chip.errors, shorts, notnop);
		if (bad == 0 && chip.errors == 0 && shorts == 0 && notnop == 0 && moved == 21 && pal === 1'b1 && pll.sel && reads > 5000)
			$display("OK"); else $display("BAD");
		$finish;
	end
endmodule
