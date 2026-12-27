// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-ins for de25/rtl/pll.sv's IP (c64_elab.sh, c64_clksw.sh): the two IOPLLs as fixed clocks, and mm_clkmux as
// intelclkctrl's glitch-free selector without ENABLE (three flops per input, the last on the falling edge).
`timescale 1ps/1ps
`default_nettype none
module c64_pll_model #(parameter integer T = 15860, P = 11800, T48 = 21146, START = 0, LOCK = 200000)
(
	input  wire rst,
	output reg  o0 = 1'b0,
	output reg  o1 = 1'b0,
	output reg  o2 = 1'b0,
	output reg  o3 = 1'b0,
	output reg  locked = 1'b0
);
`ifndef VERILATOR
initial begin
	#(START);
	forever begin
		#(T / 2); o0 = rst ? 1'b0 : ~o0;
		if (rst) o1 = 1'b0; else if (o0) o1 = ~o1;
	end
end
always @(o0) o2 <= #(P) o0;
initial forever begin #(T48 / 2); o3 = rst ? 1'b0 : ~o3; end
initial begin
	#(START + LOCK);
	forever begin @(posedge o0 or posedge rst); locked = ~rst; end
end
`endif
endmodule

module de25_pll_core(input wire refclk, input wire rst,
	output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire outclk_3, output wire locked);
parameter integer START = 0;
c64_pll_model #(.T(15860), .P(11800), .START(START)) m(.rst(rst), .o0(outclk_0), .o1(outclk_1), .o2(outclk_2), .o3(outclk_3),
	.locked(locked));
endmodule

module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire locked);
parameter integer START = 1234;
wire nc;
c64_pll_model #(.T(15278), .P(11300), .START(START)) m(.rst(rst), .o0(outclk_0), .o1(outclk_1), .o2(outclk_2), .o3(nc),
	.locked(locked));
endmodule

module mm_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, output wire outclk);
`ifdef VERILATOR
wire s = clkselect;
`else
parameter integer DSEL = 0;   // ps later than the pin: the bench lets the selectors move at different times
reg s = 1'b0;
always @(clkselect) s <= #(DSEL) clkselect;
`endif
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
