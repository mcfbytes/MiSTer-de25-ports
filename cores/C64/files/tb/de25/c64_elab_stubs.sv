// SPDX-License-Identifier: GPL-3.0-or-later
// c64_elab.sh's black box for the RAM primitive that de25/rtl/ram_a5.sv instantiates: its parameters and ports, no function.
(* blackbox *) module altera_syncram #(
	parameter operation_mode = "", width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 8, widthad_b = 8, numwords_b = 256,
	parameter address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	parameter clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	parameter read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "",
	parameter init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = ""
) (
	input  wire                 clock0, clock1,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	input  wire                 wren_a,
	output wire [width_a-1:0]   q_a,
	input  wire [widthad_b-1:0] address_b,
	output wire [width_b-1:0]   q_b
);
endmodule
