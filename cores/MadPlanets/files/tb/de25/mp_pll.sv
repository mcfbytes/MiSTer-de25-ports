// SPDX-License-Identifier: GPL-3.0-or-later
// The IOPLL's stand-in: 40 and 80 MHz, edges together; it runs before it locks, as the real one does.
`timescale 1ns/1ps
module de25_pll_core(input wire refclk, input wire rst, output reg outclk_0, output reg outclk_1, output reg locked);
initial {outclk_0, outclk_1, locked} = 3'b000;
`ifndef MP_LINT
integer n = 0;
initial begin
	wait (rst === 1'b1); wait (rst === 1'b0);
	forever begin #6.25; n = n + 1; outclk_1 = n[0]; outclk_0 = n[1] ^ n[0]; locked = n > 200; end
end
`endif
endmodule
