// SPDX-License-Identifier: GPL-3.0-or-later
// Port A's keeper in rtl/cr_top.sv: the DE25 register beside the DE10 loop, written as the latch it is, on one
// pia6520 with random writes. They must agree on every clock from the first direction write after a reset.
`timescale 1ns/1ps
module cv_porta_tb;
reg clk = 0, reset = 1, strobe = 0, we = 0, ena = 0;
reg [1:0] addr = 0;
reg [7:0] din = 0;
wire [7:0] pia_pa, pa_ddr;
always #5 clk = ~clk;

pia6520 pia(.data_out(), .data_in(din), .addr(addr), .strobe(strobe), .we(we), .irq(), .porta_out(pia_pa), .porta_in(8'hFF),
	.portb_out(), .portb_in(8'hFF), .DDRA(pa_ddr), .DDRB(), .ca2_oe(), .cb2_oe(), .ca1_in(1'b1), .ca2_out(), .ca2_in(1'b1),
	.cb1_in(1'b1), .cb2_out(), .cb2_in(1'b1), .clk(clk), .clk_ena(ena), .reset(reset));

// the DE10 text: a pin that is let go keeps its level
reg [7:0] loop = 0;
always @* loop = (pa_ddr & pia_pa) | (~pa_ddr & loop);

// the DE25 text
reg  [7:0] pa_keep = 8'h00;
wire [7:0] undriven_mask_a = ~pa_ddr & pa_keep;
wire [7:0] pa_mask = (pa_ddr & pia_pa) | undriven_mask_a;
`ifdef CV_FAULT_LEVEL
always @(posedge clk) pa_keep <= pa_ddr & pia_pa;       // planted: the level lasts one clock
`elsif CV_FAULT_FOLLOW
always @(posedge clk) pa_keep <= pia_pa;                // planted: a released pin follows the data register
`else
always @(posedge clk) pa_keep <= pa_mask;
`endif

integer i, k, bad = 0, checks = 0, falls = 0;
reg [7:0] known = 0, ddr_d = 0;
always @(negedge clk) begin
	if (reset) known = 0;
	else begin
		known = known | pa_ddr;        // a bit counts once the PIA has driven it
		checks = checks + 1;
		if ((pa_mask ^ loop) & known) bad = bad + 1;
		if (ddr_d & ~pa_ddr) falls = falls + 1;
	end
	ddr_d = pa_ddr;
end

task cycle(input s, input w, input [1:0] a, input [7:0] d);   // one CPU cycle: 21 clocks, the enable in the middle
begin
	@(posedge clk) #1 strobe = s; we = w; addr = a; din = d;
	repeat (10) @(posedge clk);
	#1 ena = 1; @(posedge clk) #1 ena = 0;
	repeat (9) @(posedge clk);
end
endtask

initial begin
	for (k = 0; k < 20; k = k + 1) begin
		reset = 1; repeat (3) cycle(0, 0, 0, 0);
		reset = 0;
		for (i = 0; i < 1000; i = i + 1)
			cycle($random, $random, ($random & 3) ? {1'b0, 1'($random)} : 2'($random), $random);
	end
	if (bad == 0 && falls > 100) $display("PASSED: cv_porta, %0d clocks, %0d direction falls", checks, falls);
	else $display("FAILED: cv_porta, %0d differences, %0d direction falls", bad, falls);
	$finish;
end
endmodule
