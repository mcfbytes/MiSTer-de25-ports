// SPDX-License-Identifier: GPL-3.0-or-later
// What upstream's altsyncram instances are on a Cyclone V: both ports register their address (an M10K cannot do else; Intel's
// module has no ADDRESS_REG_A), each reads back its own write, and the other port's write in the same clock gives the old byte.
// Intel promises nothing for that last case. irobot_ram.sh checks this text against Intel's altera_mf.v.
`timescale 1ns/1ps
module altsyncram #(parameter address_reg_a = "", address_reg_b = "CLOCK1", clock_enable_input_a = "", clock_enable_input_b = "",
	clock_enable_output_a = "", clock_enable_output_b = "", intended_device_family = "", lpm_type = "", operation_mode = "",
	outdata_reg_a = "UNREGISTERED", outdata_reg_b = "UNREGISTERED", power_up_uninitialized = "", ram_block_type = "",
	read_during_write_mode_mixed_ports = "", read_during_write_mode_port_a = "", read_during_write_mode_port_b = "",
	parameter integer numwords_a = 1, numwords_b = 1, widthad_a = 1, widthad_b = 1, width_a = 1, width_b = 1, width_byteena_a = 1, width_byteena_b = 1)
(
	input clock0, clock1, aclr0, aclr1, addressstall_a, addressstall_b, clocken0, clocken1, clocken2, clocken3, rden_a, rden_b,
	input wren_a, wren_b, input [0:0] byteena_a, byteena_b, output [2:0] eccstatus,
	input [widthad_a-1:0] address_a, input [widthad_b-1:0] address_b, input [width_a-1:0] data_a, input [width_b-1:0] data_b,
	output [width_a-1:0] q_a, output [width_b-1:0] q_b
);
reg [width_a-1:0] mem [0:numwords_a-1];
reg [width_a-1:0] ra = 0, ra2 = 0; reg [width_b-1:0] rb = 0;
integer i;
initial for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	ra <= wren_a ? data_a : mem[address_a];
	ra2 <= ra;
end
always @(posedge clock1) begin
	if (wren_b) mem[address_b] <= data_b;
	rb <= wren_b ? data_b : mem[address_b];
end
assign q_a = outdata_reg_a == "CLOCK0" ? ra2 : ra, q_b = rb, eccstatus = 0;
endmodule
