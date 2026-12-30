// SPDX-License-Identifier: GPL-3.0-or-later
// Simulation models: the DE10's altsyncram as rtl/dpram.vhd sets it up, and the two altera_syncram forms ram_a5.sv uses.
`timescale 1ns/1ps
// two ports, two clocks, both with registered addresses, output unregistered, a port reads its own new data
module pacman_dpram_model #(parameter AW = 8, parameter DW = 8) (
	input [AW-1:0] address_a, address_b, input clock_a, clock_b, enable_a, enable_b, wren_a, wren_b,
	input [DW-1:0] data_a, data_b, output reg [DW-1:0] q_a, q_b);
reg [DW-1:0] mem [0:2**AW-1];
integer i; initial begin for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0; q_a = 0; q_b = 0; end
always @(posedge clock_a) if (enable_a) begin
	if (wren_a) begin mem[address_a] <= data_a; q_a <= data_a; end else q_a <= mem[address_a];
end
always @(posedge clock_b) if (enable_b) begin
	if (wren_b) begin mem[address_b] <= data_b; q_b <= data_b; end else q_b <= mem[address_b];
end
endmodule

module altera_syncram #(
	parameter operation_mode = "DUAL_PORT", parameter width_a = 8, parameter widthad_a = 8, parameter numwords_a = 256,
	parameter width_b = 8, parameter widthad_b = 8, parameter numwords_b = 256, parameter address_reg_b = "CLOCK1",
	parameter outdata_reg_a = "", parameter outdata_reg_b = "", parameter outdata_aclr_a = "", parameter outdata_aclr_b = "",
	parameter clock_enable_input_a = "", parameter clock_enable_input_b = "", parameter clock_enable_output_a = "",
	parameter clock_enable_output_b = "", parameter read_during_write_mode_port_a = "",
	parameter read_during_write_mode_mixed_ports = "", parameter power_up_uninitialized = "", parameter init_file = "",
	parameter ram_block_type = "", parameter intended_device_family = "", parameter lpm_type = "") (
	input clock0, input clock1, input [widthad_a-1:0] address_a, input [width_a-1:0] data_a, input wren_a,
	input [widthad_b-1:0] address_b, output reg [width_a-1:0] q_a, output reg [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i; initial begin for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0; q_a = 0; q_b = 0; end
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= mem[address_a];
end
// a read of the word being written at the same edge is DONT_CARE: here unknown, which shows as a difference
always @(posedge clock1) q_b <= mem[address_b];
endmodule
