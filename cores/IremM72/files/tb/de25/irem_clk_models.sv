// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-ins for de25/rtl/pll.sv's IP in the benches: three free-running IOPLLs at the rates of de25/core_mhz, vid_mhz and vid_alt_mhz,
// and intelclkctrl's glitch-free selector without ENABLE (three flops for each input, the last on the falling edge).
`timescale 1ps/1ps
`default_nettype none
module irem_pll_model #(parameter integer HALF = 5208, P = 7292, START = 0, LOCK = 2_000_000)
	(input wire rst, output reg o0, output reg o1, output reg o2, output reg locked);
integer n = 0;
initial begin {o0, o1, o2} = 0; #(START); forever begin #(HALF); o0 = !o0; n = (n + 1) % 6; if (n == 1) o1 = 1; else if (n == 4) o1 = 0; end end
initial begin #(START + P); forever #(HALF) o2 = !o2; end
initial begin locked = 0; #1 wait (!rst); #(LOCK) locked = 1; end
endmodule

module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
irem_pll_model #(.HALF(5208), .P(7292)) m(rst, outclk_0, outclk_1, outclk_2, locked);
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
irem_pll_model #(.HALF(5027), .P(7050), .START(1234)) m(rst, outclk_0, outclk_1, outclk_2, locked);
endmodule
module de25_pll_vid_alt(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
wire a0, a1, a2, al;
irem_pll_model #(.HALF(4776), .P(6550), .START(2718)) m(rst, a0, a1, a2, al);
// at an HVIO site: without a reference in the first microsecond it never locks (docs/DE25_PLL.md 2.2)
reg [3:0] n = 0; reg ok = 0;
always @(posedge refclk) if (n != 15) n <= n + 1;
initial #1000000 ok = n == 15;
assign {outclk_0, outclk_1, outclk_2, locked} = {a0, a1, a2, al} & {4{ok}};
endmodule

module mm_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, output wire outclk);
parameter integer DSEL = 0;                 // ps after the pin: the bench lets the selectors move at different times
reg s = 1'b0;
always @(clkselect) s <= #(DSEL) clkselect;
reg [1:0] e0 = 2'b00, e1 = 2'b00, e2 = 2'b00;
wire q0 = ~s & ~e2[1];
wire q1 =  s & ~e2[0];
always @(posedge inclk0x) begin e0[0] <= q0; e1[0] <= e0[0]; end
always @(negedge inclk0x) e2[0] <= e1[0];
always @(posedge inclk1x) begin e0[1] <= q1; e1[1] <= e0[1]; end
always @(negedge inclk1x) e2[1] <= e1[1];
assign outclk = (inclk0x & e2[0]) | (inclk1x & e2[1]);
endmodule
`default_nettype wire
