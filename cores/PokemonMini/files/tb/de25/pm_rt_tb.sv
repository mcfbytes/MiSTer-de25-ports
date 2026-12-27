// SPDX-License-Identifier: GPL-3.0-or-later
// The 32 kHz parts, rtl/timer.sv, timer256.sv and rtc.sv: the DE25 text on the clk_sys enable that pokemon_mini.sv makes
// (rt_phase.vh, cut out of it by pm_rt.sh) beside upstream's text (up_*) on its own 4.194756 MHz clock. It counts what
// arrives. The DE25 side must lose nothing; upstream's losses are printed for de25/NOTES.md, not judged.
`timescale 1ns/1ps
module tb;
reg clk_sys = 0, clk_rt = 0;
always #15.625 clk_sys = ~clk_sys;
always #119.196 clk_rt = ~clk_rt;                  // 4.194772 MHz: upstream's PLL to 4 ppm, at the bench's precision

integer MS = 3000;
initial if (!$value$plusargs("MS=%d", MS)) MS = 3000;

reg [2:0] minx_clk_prescale = 0;
always @(posedge clk_sys) minx_clk_prescale <= minx_clk_prescale + 1'd1;
`include "rt_phase.vh"

reg [6:0] clk_rt_prescale = 0;
always @(posedge clk_rt) clk_rt_prescale <= clk_rt_prescale + 1'd1;
wire up_ce = &clk_rt_prescale;

wire ce4 = &minx_clk_prescale;
reg  half = 0;
always @(posedge clk_sys) if (ce4) half <= ~half;
wire ce2 = ce4 & half;

reg         reset = 1, wr = 0;
reg  [23:0] a = 0;
reg   [7:0] d = 0;

wire  [2:0] n_irq, u_irq;
wire  [3:0] n_256, u_256;
wire        n_osc, u_osc;
timer    #(24'h2018, 24'h2019, 24'h2030, 24'h2032, 24'h2034, 24'h2036) n_t(.clk(clk_sys), .clk_ce(ce4), .clk_ce_cpu(ce2), .clk_rt(1'b0),
	.clk_rt_ce(clk_rt_ce), .reset(reset), .bus_write(wr), .bus_read(1'b0), .bus_address_in(a), .bus_data_in(d), .bus_data_out(), .irqs(n_irq), .tout(), .osc256(n_osc));
up_timer #(24'h2018, 24'h2019, 24'h2030, 24'h2032, 24'h2034, 24'h2036) u_t(.clk(clk_sys), .clk_ce(ce4), .clk_ce_cpu(ce2), .clk_rt(clk_rt),
	.clk_rt_ce(up_ce), .reset(reset), .bus_write(wr), .bus_read(1'b0), .bus_address_in(a), .bus_data_in(d), .bus_data_out(), .irqs(u_irq), .tout(), .osc256(u_osc));
timer256    n_2(.clk(clk_sys), .clk_ce(ce2), .clk_rt(1'b0), .clk_rt_ce(clk_rt_ce), .reset(reset), .bus_write(wr), .bus_read(1'b0),
	.bus_address_in(a), .bus_data_in(d), .bus_data_out(), .irqs(n_256), .osc256(n_osc));
up_timer256 u_2(.clk(clk_sys), .clk_ce(ce2), .clk_rt(clk_rt), .clk_rt_ce(up_ce), .reset(reset), .bus_write(wr), .bus_read(1'b0),
	.bus_address_in(a), .bus_data_in(d), .bus_data_out(), .irqs(u_256), .osc256(u_osc));
wire [7:0] n_rd, u_rd;
rtc         n_r(.clk(clk_sys), .clk_ce(ce2), .clk_rt(1'b0), .clk_rt_ce(clk_rt_ce), .reset(reset), .bus_write(wr), .bus_address_in(a), .bus_data_in(d), .bus_data_out(n_rd));
up_rtc      u_r(.clk(clk_sys), .clk_ce(ce2), .clk_rt(clk_rt), .clk_rt_ce(up_ce), .reset(reset), .bus_write(wr), .bus_address_in(a), .bus_data_in(d), .bus_data_out(u_rd));

// a bus write as the CPU makes one: write high over one CPU enable, the address and data for two more
task write(input [23:0] at, input [7:0] v);
	begin
		@(negedge clk_sys); while (!ce2) @(negedge clk_sys);
		a = at; d = v;
		@(posedge clk_sys); #1 wr = 1;
		@(negedge clk_sys); while (!ce2) @(negedge clk_sys);
		@(posedge clk_sys); #1 wr = 0;
		repeat (2) begin @(negedge clk_sys); while (!ce2) @(negedge clk_sys); end
	end
endtask

// what the interrupt controller takes: its registers load on the falling edge with the CPU's enable
integer n_c[0:3], u_c[0:3], n_ti = 0, u_ti = 0, n_tk = 0, u_tk = 0, ticks = 0, i, errors = 0;
reg run = 0;
always @(negedge clk_sys) if (run && ce2) begin
	for (i = 0; i < 4; i = i + 1) begin
		if (n_256[i]) n_c[i] = n_c[i] + 1;
		if (u_256[i]) u_c[i] = u_c[i] + 1;
	end
	if (n_irq[1]) n_ti = n_ti + 1;
	if (u_irq[1]) u_ti = u_ti + 1;
end
reg [15:0] n_q = 0, u_q = 0;
always @(posedge clk_sys) begin
	n_q <= n_t.timer; u_q <= u_t.timer;
	if (run && n_q != n_t.timer) n_tk = n_tk + 1;
	if (run && u_q != u_t.timer) u_tk = u_tk + 1;
	if (run && clk_rt_ce) ticks = ticks + 1;
end

task near(input [8*32:1] what, input integer got, input integer want);
	begin
		$display("%0s: %0d, wanted %0d", what, got, want);
		if (got > want + 1 || got < want - 1) begin errors = errors + 1; $display("  WRONG"); end
	end
endtask

initial begin
	for (i = 0; i < 4; i = i + 1) begin n_c[i] = 0; u_c[i] = 0; end
	repeat (100) @(posedge clk_sys);
	reset = 0;
	write(24'h2032, 8'hFF); write(24'h2033, 8'h03);   // 1024 ticks from one zero to the next
	write(24'h2034, 8'h00); write(24'h2035, 8'h00);
	write(24'h2018, 8'h00); write(24'h2019, 8'h01);   // the 32 kHz oscillator, no division
	write(24'h2030, 8'h86);                           // 16 bits, load, run
	write(24'h2040, 8'h03); write(24'h2008, 8'h03);   // the 256 Hz timer and the seconds: clear, run
	run = 1;
	#(MS * 1000000.0);
	run = 0;
	near("32768 Hz ticks",         ticks, MS * 4096 / 125);
	near("timer steps",            n_tk,  MS * 4096 / 125);
	near("timer interrupts",       n_ti,  MS * 32 / 1000);
	near("32 Hz interrupts",       n_c[0], MS * 32 / 1000);
	near("8 Hz interrupts",        n_c[1], MS * 8 / 1000);
	near("2 Hz interrupts",        n_c[2], MS * 2 / 1000);
	near("1 Hz interrupts",        n_c[3], MS / 1000);
	a = 24'h2009; #1000;
	near("seconds",                n_rd, MS / 1000);
	$display("upstream: %0d timer steps, %0d timer interrupts, %0d %0d %0d %0d interrupts at 32, 8, 2, 1 Hz, %0d seconds",
		u_tk, u_ti, u_c[0], u_c[1], u_c[2], u_c[3], u_rd);
	$display("%s: pm_rt, %0d ms, %0d errors", errors ? "FAILED" : "PASSED", MS, errors);
	$finish;
end
endmodule
