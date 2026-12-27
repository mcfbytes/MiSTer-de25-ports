// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/zxn_lock.sh's vendor RAMs: altsyncram and altdpram for the DE10's text, altera_syncram for ram_a5.sv. Where the device
// promises nothing (a read of the word being written, altera_syncram's own port during a write) altera_syncram gives the wrong bits.
`timescale 1ns/1ps
module altsyncram #(parameter address_reg_b = "", clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "",
	clock_enable_output_b = "", indata_reg_b = "", init_file = " ", intended_device_family = "", lpm_type = "", numwords_a = 2, numwords_b = 2,
	operation_mode = "", outdata_aclr_a = "", outdata_aclr_b = "", outdata_reg_a = "", outdata_reg_b = "", power_up_uninitialized = "",
	read_during_write_mode_port_a = "", read_during_write_mode_port_b = "", widthad_a = 1, widthad_b = 1, width_a = 1, width_b = 1,
	width_byteena_a = 1, width_byteena_b = 1, wrcontrol_wraddress_reg_b = "")
	(input wire [widthad_a-1:0] address_a, input wire [widthad_b-1:0] address_b, input wire clock0, clock1, clocken0, clocken1,
	input wire [width_a-1:0] data_a, input wire [width_b-1:0] data_b, input wire wren_a, wren_b, output reg [width_a-1:0] q_a, output reg [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i;
initial begin
	for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
	if (init_file != " ") $readmemb(`ZXN_MIF, mem);
end
always @(posedge clock0) if (clocken0) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? data_a : mem[address_a]; end
always @(posedge clock1) if (clocken1) begin if (wren_b) mem[address_b] <= data_b; q_b <= wren_b ? data_b : mem[address_b]; end
endmodule

module altdpram #(parameter indata_aclr = "", indata_reg = "", intended_device_family = "", lpm_type = "", outdata_aclr = "", outdata_reg = "",
	ram_block_type = "", rdaddress_aclr = "", rdaddress_reg = "", rdcontrol_aclr = "", rdcontrol_reg = "", width = 1, widthad = 1, width_byteena = 1,
	wraddress_aclr = "", wraddress_reg = "", wrcontrol_aclr = "", wrcontrol_reg = "")
	(input wire [width-1:0] data, input wire inclock, input wire [widthad-1:0] rdaddress, wraddress, input wire wren, output wire [width-1:0] q);
reg [width-1:0] mem [0:2**widthad-1];
integer i;
initial for (i = 0; i < 2**widthad; i = i + 1) mem[i] = 0;
always @(posedge inclock) if (wren) mem[wraddress] <= data;
assign q = mem[rdaddress];
endmodule

module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1, widthad_b = 1,
	numwords_b = 2, address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = " ",
	ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i;
initial begin
	for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
	if (init_file != " ") $readmemb(`ZXN_MIF, mem);
end
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= wren_a ? ~data_a : mem[address_a];
end
// clock0 is high here only if both clocks rose together
always @(posedge clock1) q_b <= (clock0 && wren_a && address_a == address_b) ? ~data_a : mem[address_b];
endmodule
