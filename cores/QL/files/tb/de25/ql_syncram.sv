// SPDX-License-Identifier: GPL-3.0-or-later
// A model of the vendor's altera_syncram for the forms this core uses: single port, and one write port with one read port, both
// unregistered. A read of the word being written gives x, as DONT_CARE allows. A memory with an init file holds a pattern.
`timescale 1ns/1ps
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1, widthad_b = 1,
	numwords_b = 2, address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", init_file = " ",
	ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output reg [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i;
initial for (i = 0; i < numwords_a; i = i + 1) mem[i] = init_file == " " ? 0 : i * 40503 + 1443;   // a ROM: a pattern
always @(posedge clock0) begin
	if (wren_a) begin mem[address_a] <= data_a; q_a <= 'x; end
	else q_a <= mem[address_a];
end
always @(posedge clock1) q_b <= (wren_a && address_a == address_b) ? 'x : mem[address_b];
endmodule
