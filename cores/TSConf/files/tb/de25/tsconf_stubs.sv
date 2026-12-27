// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-ins for elaborating the TSConf core (tb/de25/tsconf_top.sh): its four-output PLL, and altera_syncram's two forms as
// ram_a5.sv makes them. They have the ports, not the behaviour: no bench runs on them.
`timescale 1ps/1ps
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire outclk_3, output wire locked);
assign {outclk_0, outclk_1, outclk_2, outclk_3} = {4{refclk}};
assign locked = ~rst;
endmodule

module altera_syncram #(
	parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1, widthad_b = 1, numwords_b = 2,
	parameter address_reg_b = "", outdata_reg_a = "", outdata_reg_b = "", outdata_aclr_a = "", outdata_aclr_b = "",
	parameter clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	parameter read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "",
	parameter init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = ""
) (
	input  wire                 clock0,
	input  wire                 clock1,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	input  wire                 wren_a,
	output reg  [width_a-1:0]   q_a,
	input  wire [widthad_b-1:0] address_b,
	output reg  [width_b-1:0]   q_b
);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= mem[address_a];
end
always @(posedge clock1) q_b <= mem[address_b];
endmodule
