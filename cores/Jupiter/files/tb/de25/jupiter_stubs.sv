// SPDX-License-Identifier: GPL-3.0-or-later
// Bench stand-ins for the two RAM primitives of this core: altera_syncram as de25/rtl/ram_a5.sv makes it for the ROM,
// and (JUP_DE10) altsyncram as rtl/dpram.v makes it. JUP_HEX names the ROM's contents, made from rtl/ace.mif.
`timescale 1ps/1ps
`ifndef JUP_HEX
`define JUP_HEX ""
`endif

module altera_syncram #(
	parameter operation_mode = "SINGLE_PORT", width_a = 8, widthad_a = 8, numwords_a = 256,
	parameter outdata_reg_a = "UNREGISTERED", outdata_aclr_a = "NONE",
	parameter clock_enable_input_a = "BYPASS", clock_enable_output_a = "BYPASS",
	parameter read_during_write_mode_port_a = "DONT_CARE", power_up_uninitialized = "FALSE", init_file = "",
	parameter ram_block_type = "M20K", intended_device_family = "Agilex 5", lpm_type = "altera_syncram",
	// ram_a5.sv's two-clock form names these; nothing here uses that form
	parameter width_b = 8, widthad_b = 8, numwords_b = 256, address_reg_b = "", outdata_reg_b = "", outdata_aclr_b = "",
	parameter clock_enable_input_b = "", clock_enable_output_b = "", read_during_write_mode_mixed_ports = ""
) (
	input  wire                 clock1,
	input  wire [widthad_b-1:0] address_b,
	output wire [width_b-1:0]   q_b,
	input  wire                 clock0,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	input  wire                 wren_a,
	output reg  [width_a-1:0]   q_a
);
reg [width_a-1:0] mem [0:numwords_a-1];
assign q_b = 0;
integer i;
initial begin
	for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
	if (init_file != "" && `JUP_HEX != "") $readmemh(`JUP_HEX, mem);
end
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= mem[address_a];
end
endmodule

`ifdef JUP_DE10
module altsyncram #(
	parameter wrcontrol_wraddress_reg_b = "", address_reg_b = "", indata_reg_b = "", numwords_a = 256, numwords_b = 256,
	parameter widthad_a = 8, widthad_b = 8, width_a = 8, width_b = 8, width_byteena_a = 1, width_byteena_b = 1, init_file = "",
	parameter clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	parameter intended_device_family = "", lpm_type = "", operation_mode = "", outdata_aclr_a = "", outdata_aclr_b = "",
	parameter outdata_reg_a = "", outdata_reg_b = "", power_up_uninitialized = "",
	parameter read_during_write_mode_mixed_ports = "", read_during_write_mode_port_a = "", read_during_write_mode_port_b = ""
) (
	input  wire [widthad_a-1:0] address_a, input wire [widthad_b-1:0] address_b,
	input  wire clock0, clock1, aclr0, aclr1, addressstall_a, addressstall_b, byteena_a, byteena_b,
	input  wire clocken0, clocken1, clocken2, clocken3, rden_a, rden_b, wren_a, wren_b,
	input  wire [width_a-1:0] data_a, input wire [width_b-1:0] data_b,
	output reg  [width_a-1:0] q_a, output reg [width_b-1:0] q_b, output wire [2:0] eccstatus
);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i;
assign eccstatus = 0;
initial begin
	for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
	if (init_file != "") $readmemh(`JUP_HEX, mem);
end
// each port reads its own new data; the other port's, in the same clock, is the old word here (undefined in the device)
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	if (wren_b) mem[address_b] <= data_b;
	q_a <= wren_a ? data_a : mem[address_a];
	q_b <= wren_b ? data_b : mem[address_b];
end
endmodule
`endif
