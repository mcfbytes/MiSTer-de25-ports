// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-ins for de25/rtl/pll.sv's IP (sms_lint.sh, sms_clksw.sh): the two IOPLLs as fixed clocks, and sms_clkmux as
// intelclkctrl's glitch-free selector without ENABLE (three flops per input, the last on the falling edge).
`timescale 1ps/1ps
`default_nettype none
module sms_pll_model #(parameter integer T = 18796, P = 14500, START = 0, LOCK = 200000)
(
	input  wire rst,
	output reg  o0 = 1'b0,
	output reg  o1 = 1'b0,
	output reg  locked = 1'b0
);
`ifndef VERILATOR
initial begin
	#(START);
	forever begin #(T / 2); o0 = rst ? 1'b0 : ~o0; end
end
always @(o0) o1 <= #(P) o0;
initial begin
	#(START + LOCK);
	forever begin @(posedge o0 or posedge rst); locked = ~rst; end
end
`endif
endmodule

module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal,
	output wire outclk_0, output wire outclk_1, output wire locked);
parameter integer START = 0;
sms_pll_model #(.T(18796), .START(START)) m(.rst(rst | ~permit_cal), .o0(outclk_0), .o1(outclk_1), .locked(locked));
endmodule

module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
parameter integer START = 1234;
sms_pll_model #(.T(18624), .START(START)) m(.rst(rst), .o0(outclk_0), .o1(outclk_1), .locked(locked));
endmodule

module sms_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, output wire outclk);
`ifdef VERILATOR
wire s = clkselect;
`else
parameter integer DSEL = 0;   // ps later than the pin: the bench lets the two selectors move at different times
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
