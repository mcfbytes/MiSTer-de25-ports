// SPDX-License-Identifier: GPL-3.0-or-later
// Bench stand-in for altera_syncram as de25/rtl/ram_a5.sv's a5_spram_sz and a5_dpram_difclk make it: contents from a hex
// file, and an unknown value wherever the device gives no promise (DONT_CARE in both forms).
`timescale 1ns/1ps
module altera_syncram #(
	parameter operation_mode = "SINGLE_PORT", width_a = 8, widthad_a = 8, numwords_a = 256,
	parameter outdata_reg_a = "UNREGISTERED", outdata_aclr_a = "NONE",
	parameter clock_enable_input_a = "BYPASS", clock_enable_output_a = "BYPASS",
	parameter read_during_write_mode_port_a = "DONT_CARE", power_up_uninitialized = "FALSE", init_file = "",
	parameter ram_block_type = "M20K", intended_device_family = "Agilex 5", lpm_type = "altera_syncram",
	parameter width_b = 8, widthad_b = 8, numwords_b = 256, address_reg_b = "CLOCK1", outdata_reg_b = "UNREGISTERED",
	parameter outdata_aclr_b = "NONE", clock_enable_input_b = "BYPASS", clock_enable_output_b = "BYPASS",
	parameter read_during_write_mode_mixed_ports = "DONT_CARE"
) (
	input  wire                 clock0,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	input  wire                 wren_a,
	output reg  [width_a-1:0]   q_a,
	input  wire                 clock1,
	input  wire [widthad_b-1:0] address_b,
	output reg  [width_b-1:0]   q_b
);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i;
initial begin
	for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
	if (init_file != "") $readmemh(init_file, mem);
end
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= wren_a ? {width_a{1'bx}} : mem[address_a];
end
generate if (operation_mode == "DUAL_PORT") begin : b
	always @(posedge clock1) q_b <= (wren_a && address_a == address_b) ? {width_b{1'bx}} : mem[address_b];
end endgenerate
endmodule
