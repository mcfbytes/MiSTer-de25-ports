// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/*_top.sh, yosys only: the framework's audio filter takes real parameters, which yosys's front end refuses
module IIR_filter #(parameter use_params = 1, stereo = 1, parameter real coeff_x = 0, coeff_x0 = 0, coeff_x1 = 0, coeff_x2 = 0,
	coeff_y0 = 0, coeff_y1 = 0, coeff_y2 = 0)
(
	input clk, input reset, input ce, input sample_ce, input [39:0] cx, input [7:0] cx0, input [7:0] cx1, input [7:0] cx2,
	input [23:0] cy0, input [23:0] cy1, input [23:0] cy2, input [15:0] input_l, input_r, output [15:0] output_l, output_r
);
assign output_l = input_l, output_r = input_r;
endmodule
