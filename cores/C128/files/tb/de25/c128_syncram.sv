// SPDX-License-Identifier: GPL-3.0-or-later
`timescale 1ps/1ps
// altera_syncram as ram_a5.sv uses it here: SINGLE_PORT, and DUAL_PORT (port A writes, port B reads). Data one clock after
// the address; what the chip leaves undefined (a single port's read while it writes, a colliding read) is x
module altera_syncram #(parameter operation_mode = "", width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 8, widthad_b = 8,
	numwords_b = 256, address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = "",
	ram_block_type = "", intended_device_family = "", lpm_type = "")
(input clock0, input clock1, input [widthad_a-1:0] address_a, input [width_a-1:0] data_a, input wren_a,
	input [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b, output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i; initial for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
time tw = 0; reg [widthad_a-1:0] aw = 0;
always @(posedge clock0) begin
	q_a <= wren_a ? {width_a{1'bx}} : mem[address_a];
	if (wren_a) begin mem[address_a] <= data_a; tw = $time; aw = address_a; end
end
always @(posedge clock1) q_b <= (wren_a && address_a == address_b) || (tw != 0 && $time - tw < 200 && aw == address_b) ?
	{width_b{1'bx}} : mem[address_b];
endmodule
