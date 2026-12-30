// SPDX-License-Identifier: GPL-3.0-or-later
// The IOPLL's stand-in: 48 and 12 MHz with coinciding rising edges; it runs before it locks, as the real one does.
`timescale 1ns/1ps
module de25_pll_core(input wire refclk, input wire rst, output reg outclk_0, output reg outclk_1, output reg locked);
initial {outclk_0, outclk_1, locked} = 3'b000;
`ifndef ROB_LINT
integer n = 0;
initial begin
	wait (rst === 1'b1); wait (rst === 1'b0);
	// one half period of 48 MHz a step; both change in one statement
	forever begin #10.417; n = n + 1; {outclk_0, outclk_1} = {n[0], n[2:0] >= 3'd1 && n[2:0] <= 3'd4}; locked = n > 200; end
end
`endif
endmodule
