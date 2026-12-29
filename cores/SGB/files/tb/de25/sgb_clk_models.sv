// SPDX-License-Identifier: GPL-3.0-or-later
// The benches' stand-ins for de25/rtl/pll.sv's IP: the two IOPLLs as aligned clocks with a shifted third output, and
// the clock buffer as a wire (tb/de25/sgb_clksw.sh, sgb_emu.sh).
`timescale 1ps/1ps

module sgb_pll_model #(parameter integer T = 11640, P = 6747, START = 0) (input rst, output reg o0, o1, o2, locked);
reg [1:0] n = 2'd0;
reg o0p = 1'b0; // o0 before its last half period
initial begin
	{o0, o1, o2, locked} = 4'd0;
	#(START);
	forever begin #(T/2) o0p = o0; o0 = ~rst & ~o0; if (o0) begin o1 = ~n[1]; n = n + 2'd1; end end
end
// o2 is o0 a phase P later, 0 < P < T; its own loop, as Verilator loses edges of a delay longer than they are apart
initial begin #(START + P); forever begin #(T/2) o2 = (P >= T/2) ? o0p : o0; end end
always begin wait (~rst); #300000 locked = 1; wait (rst); locked = 0; end
endmodule
module de25_pll_core(input wire refclk, rst, permit_cal, output wire outclk_0, outclk_1, outclk_2, locked);
parameter integer T = 11746, P = 6836, START = 0;
sgb_pll_model #(T, P, START) m(rst, outclk_0, outclk_1, outclk_2, locked);
endmodule
module de25_pll_vid(input wire refclk, rst, output wire outclk_0, outclk_1, outclk_2, locked);
parameter integer T = 11640, P = 6747, START = 1234;
sgb_pll_model #(T, P, START) m(rst, outclk_0, outclk_1, outclk_2, locked);
endmodule
module GLOBAL(input wire in, output wire out); assign out = in; endmodule
