// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/pll.sv: every change of console, changes that come during a change, and a PLL that locks late. clk_sys never
// makes a short pulse and never stops; cfg_ready means the clock measured is the console's; it is low while cfg_model moves.
`timescale 1ps/1ps
module pll_model #(parameter integer T = 23280, parameter integer START = 0, parameter real LOCK = 300000.0)
(input rst, output reg o, output reg locked);
	initial begin o = 0; locked = 0; wait (rst === 1'b0); #(LOCK + START); fork
		forever begin o = 1; #(T/2) o = 0; #(T-T/2); end
		begin #100000 locked = 1; end
	join end
endmodule
module de25_pll_vid(input refclk, input rst, output outclk_0, output locked);
	pll_model #(.T(23280)) m(rst, outclk_0, locked);
endmodule
module de25_pll_vid_alt(input refclk, input rst, output outclk_0, output locked);
	pll_model #(.T(28194), .START(1234)) m(rst, outclk_0, locked);
endmodule
module de25_pll_vid_alt2(input refclk, input rst, output outclk_0, output locked);
	pll_model #(.T(28070), .START(7777), .LOCK(4.0e10)) m(rst, outclk_0, locked);   // 40 ms: after it is first wanted
endmodule
module de25_pll_core(input refclk, input rst, input permit_cal, output outclk_0, output locked);
	wire hold = rst | ~permit_cal;
	pll_model #(.T(28072), .START(3333)) m(hold, outclk_0, locked);
endmodule
// intelclkctrl's glitch-free selector as it is generated: three flops an input, the last on the falling edge
module de25_clkmux4(input inclk0x, input inclk1x, input inclk2x, input inclk3x, input [1:0] clkselect, input ena, output outclk);
	wire [3:0] g; wire [3:0] ck = {inclk3x, inclk2x, inclk1x, inclk0x}; reg eg = 0;
	genvar i;
	generate for (i = 0; i < 4; i = i + 1) begin : in
		reg r0 = 0, r1 = 0, r2 = 0;
		always @(posedge ck[i]) begin r0 <= (clkselect == i) & ~|(g & ~(4'd1 << i)); r1 <= r0; end
		always @(negedge ck[i]) r2 <= r1;
		assign g[i] = r2;
	end endgenerate
	wire m = |(ck & g);
	always @(*) if (!m) eg = ena;
	assign outclk = m & eg;
endmodule

module tb;
	reg clk50 = 0; always #10000 clk50 = ~clk50;
	reg up = 0; initial #50000 up = 1;
	reg [2:0] model = 0; wire clk_sys, locked, ready; wire [2:0] cfg_model;
	pll dut(.refclk(clk50), .rst(1'b0), .refclk_up(clk50), .permit_cal(up), .clk_fab(clk50), .model(model),
		.outclk_1(clk_sys), .locked(locked), .cfg_model(cfg_model), .cfg_ready(ready));

	function integer period(input [2:0] m);
		case (m)
			o2_pkg::O2_G7000, o2_pkg::O2_G7400: period = 28194;
			o2_pkg::O2_JOPAC: period = 28070;
			o2_pkg::O2_C52:   period = 28072;
			default:          period = 23280;
		endcase
	endfunction

	integer shorts = 0, bad = 0, waits = 0, i, j; real last = 0, gap = 0, t0;
	always @(clk_sys) begin
		if ($realtime > 1e6) begin
			if ($realtime - last < 11600) shorts = shorts + 1;
			if ($realtime - last > gap) gap = $realtime - last;
		end
		last = $realtime;
	end
	// a stopped clock makes no edge: look from outside too
	always @(posedge clk50) if ($realtime > 1e6 && $realtime - last > gap) gap = $realtime - last;
	// cfg_model moves only after eight clk_sys of cfg_ready low
	integer low = 0;
	always @(posedge clk_sys) low <= ready ? 0 : low + 1;
	always @(cfg_model) if ($realtime > 0 && (ready || low < 5)) begin bad = bad + 1; $display("cfg_model moved early"); end

	task settle(input [2:0] m);
	begin
		wait (ready && cfg_model == m && locked); @(posedge clk_sys); t0 = $realtime;
		repeat (1000) @(posedge clk_sys);
		if ($realtime - t0 < 1000.0*period(m) - 1 || $realtime - t0 > 1000.0*period(m) + 1) begin
			bad = bad + 1; $display("console %0d: %0.1f ps, %0d wanted", m, ($realtime - t0)/1000, period(m));
		end
		waits = waits + 1;
	end
	endtask
	initial begin
		settle(0);
		for (i = 0; i < 6; i = i + 1) for (j = 0; j < 6; j = j + 1) if (i != j && (j == 0 || i < j)) begin
			@(posedge clk_sys) model <= i; settle(i);
			@(posedge clk_sys) model <= j; settle(j);
		end
		// a second and a third choice 0 to 1.6 us after the first
		for (i = 0; i < 30; i = i + 1) begin
			@(posedge clk_sys) model <= i % 6; repeat (2*i) @(posedge clk_sys);
			model <= (i + 1 + i/6 % 5) % 6; repeat (2*i) @(posedge clk_sys); model <= (i + 2) % 6;
			if (i % 10 == 9) settle((i + 2) % 6); else #3000000;
		end
		$display("%0d settled, wrong %0d, short pulses %0d, longest time without an edge %0.1f ns", waits, bad, shorts, gap/1000);
		if (bad == 0 && shorts == 0 && gap < 250000 && waits > 30) $display("OK"); else $display("BAD");
		$finish;
	end
	initial begin #900000000000.0; $display("BAD: it never settled"); $finish; end
endmodule
