// SPDX-License-Identifier: GPL-3.0-or-later
// For toaplan_emu_tb.sv: the core PLL's outputs (81 MHz, and the SDRAM clock at the bench's phase) in both texts' modules.
`timescale 1ps/1ps
`ifdef MISTER_DE25
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output reg locked);
assign outclk_0 = toaplan_emu_tb.clk0; assign outclk_1 = toaplan_emu_tb.pad;
initial begin locked = 0; #3000000 locked = 1; end
endmodule
`else
module altera_pll #(parameter fractional_vco_multiplier = "", reference_clock_frequency = "", operation_mode = "", number_of_clocks = 1,
	output_clock_frequency0 = "", phase_shift0 = "", duty_cycle0 = 50, output_clock_frequency1 = "", phase_shift1 = "", duty_cycle1 = 50,
	pll_type = "", pll_subtype = "") (input wire refclk, rst, fbclk, output wire [1:0] outclk, output reg locked, output wire fboutclk);
assign outclk = {toaplan_emu_tb.pad, toaplan_emu_tb.clk0};
initial begin locked = 0; #3000000 locked = 1; end
endmodule
module altddio_out #(parameter width = 1, intended_device_family = "", power_up_high = "") (input wire outclock, input wire [width-1:0] datain_h, datain_l,
	output wire [width-1:0] dataout, input wire oe, outclocken, aclr, aset, sclr, sset, output wire [width-1:0] oe_out);
assign dataout = outclock;
endmodule
`endif
