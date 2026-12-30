// SPDX-License-Identifier: GPL-3.0-or-later
// Stand-ins for what the DE10 text takes from Altera. altddio_out: the SDRAM's clock pin. altsyncram (downtown_shared_ram): two ports on one clock, registers on the inputs alone,
// a port's own write read as new data, the other port's as the old word. Anything else asked of it stops the simulation.
`timescale 1ps/1ps
module altsyncram #(parameter operation_mode = "", intended_device_family = "", ram_block_type = "", width_a = 1, widthad_a = 1, numwords_a = 1,
	width_b = 1, widthad_b = 1, numwords_b = 1, width_byteena_a = 1, width_byteena_b = 1, address_reg_b = "", indata_reg_b = "",
	wrcontrol_wraddress_reg_b = "", byteena_reg_b = "", outdata_reg_a = "", outdata_reg_b = "", read_during_write_mode_port_a = "",
	read_during_write_mode_port_b = "", read_during_write_mode_mixed_ports = "", clock_enable_input_a = "", clock_enable_input_b = "",
	clock_enable_output_a = "", clock_enable_output_b = "", power_up_uninitialized = "")
(input clock0, clocken0, clocken1, clocken2, clocken3, aclr0, aclr1, input [widthad_a-1:0] address_a, input [widthad_b-1:0] address_b,
	input [width_a-1:0] data_a, input [width_b-1:0] data_b, input wren_a, wren_b, rden_a, rden_b, byteena_a, byteena_b,
	addressstall_a, addressstall_b, output reg [width_a-1:0] q_a, output reg [width_b-1:0] q_b, output [2:0] eccstatus);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i;
initial begin
	for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
	if (operation_mode != "BIDIR_DUAL_PORT" || outdata_reg_a != "UNREGISTERED" || outdata_reg_b != "UNREGISTERED" || width_a != width_b
		|| read_during_write_mode_mixed_ports != "OLD_DATA" || read_during_write_mode_port_a != "NEW_DATA_NO_NBE_READ" || address_reg_b != "CLOCK0") begin
		$display("FAIL altsyncram: not what this stand-in does"); $finish; end
end
assign eccstatus = 0;
always @(posedge clock0) begin
	q_a <= wren_a ? data_a : mem[address_a];
	q_b <= wren_b ? data_b : mem[address_b];
	if (wren_a) mem[address_a] <= data_a;
	if (wren_b) mem[address_b] <= data_b;
	if (wren_a && wren_b && address_a == address_b) $display("FAIL altsyncram: both ports write one place");
end
endmodule
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "", oe_reg = "",
	power_up_high = "", width = 1)
(input [width-1:0] datain_h, datain_l, input outclock, output [width-1:0] dataout, input aclr, aset, oe, outclocken, sclr, sset);
assign dataout = outclock ? datain_h : datain_l;
endmodule
