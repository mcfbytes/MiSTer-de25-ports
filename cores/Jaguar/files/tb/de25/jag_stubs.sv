// SPDX-License-Identifier: GPL-3.0-or-later
// Bench stand-ins for the core's IOPLL (de25/core_mhz: 106.363636 MHz, and the same 4,006 ps later) and, with JAG_REF,
// for the DE10 text's PLL and Cyclone V output cell.
`timescale 1ps/1ps

module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
`ifdef JAG_LINT
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign locked   = ~rst;
`else
reg c = 0, d = 0, l = 0;
assign outclk_0 = c;
assign outclk_1 = d;
always @(c) d <= #4006 c;
assign locked   = l;
initial begin #20000000; l = 1; end
initial begin #1000000; forever begin c = 1; #4701; c = 0; #4701; end end
`endif
endmodule

`ifdef JAG_REF
module pll(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2, output wire locked);
wire n;
assign outclk_1 = 1'b0, outclk_2 = 1'b0;
de25_pll_core p(.refclk(refclk), .rst(rst), .outclk_0(outclk_0), .outclk_1(n), .locked(locked));
endmodule

module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "",
	oe_reg = "", power_up_high = "", width = 1) (
	input wire [width-1:0] datain_h, input wire [width-1:0] datain_l, input wire outclock, output wire [width-1:0] dataout,
	input wire aclr, input wire aset, input wire oe, input wire outclocken, input wire sclr, input wire sset);
assign dataout = outclock ? datain_h : datain_l;
endmodule

module chip_id(input wire clk_50, output wire [63:0] id);
assign id = 64'h4445_3235_4E41_4E4F;    // the DE25 build's constant
endmodule
`endif
