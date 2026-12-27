// SPDX-License-Identifier: GPL-3.0-or-later
// Bench stand-ins for the RAM primitives: altera_syncram's DUAL_PORT form (write port A, read port B) as dpram_a5.sv makes it,
// and with ZX_DE10 altsyncram as rtl/dpram.v makes it. ZX_HEX names the contents of every RAM that has an init file.
`timescale 1ps/1ps
`ifndef ZX_HEX
`define ZX_HEX ""
`endif

module altera_syncram #(
	parameter operation_mode = "DUAL_PORT", width_a = 8, widthad_a = 8, numwords_a = 256,
	parameter width_b = 8, widthad_b = 8, numwords_b = 256, address_reg_b = "", outdata_reg_b = "", outdata_aclr_b = "",
	parameter clock_enable_input_a = "BYPASS", clock_enable_input_b = "", clock_enable_output_b = "",
	parameter read_during_write_mode_mixed_ports = "", power_up_uninitialized = "FALSE", init_file = "",
	parameter ram_block_type = "M20K", intended_device_family = "Agilex 5", lpm_type = "altera_syncram",
	// ram_a5.sv's one-port form names these; no RAM of this core uses that form
	parameter outdata_reg_a = "", outdata_aclr_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = ""
) (
	input  wire                 clock0,
	input  wire                 clock1,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	input  wire                 wren_a,
	output wire [width_a-1:0]   q_a,
	input  wire [widthad_b-1:0] address_b,
	output reg  [width_b-1:0]   q_b
);
reg [width_a-1:0] mem [0:numwords_a-1];
assign q_a = 0;
integer i;
initial begin
	for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
	if (init_file != "" && `ZX_HEX != "") $readmemh(`ZX_HEX, mem);
end
always @(posedge clock0) if (wren_a) begin
	if ({1'b0, address_a} >= numwords_a) $display("FAIL altera_syncram: a write to %h, past the depth", address_a);
	else mem[address_a] <= data_a;
end
always @(posedge clock1) q_b <= mem[address_b];
endmodule

`ifdef ZX_DE10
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
	if (init_file != "" && `ZX_HEX != "") $readmemh(`ZX_HEX, mem);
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
