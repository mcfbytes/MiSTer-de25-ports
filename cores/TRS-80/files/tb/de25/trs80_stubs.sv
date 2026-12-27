// SPDX-License-Identifier: GPL-3.0-or-later
// Bench stand-in for ram_a5.sv's one-port RAM block. The skin's picture is not read: its words are 0.
module altera_syncram #(
	parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "", outdata_aclr_a = "",
	parameter clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "", power_up_uninitialized = "",
	parameter init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "",
	// ram_a5.sv's two-port form names these; this core does not use it
	parameter width_b = 1, widthad_b = 1, numwords_b = 2, address_reg_b = "", outdata_reg_b = "", outdata_aclr_b = "",
	parameter clock_enable_input_b = "", clock_enable_output_b = "", read_during_write_mode_mixed_ports = ""
) (
	input  wire                 clock0, input wire clock1,
	input  wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a, output reg [width_a-1:0] q_a,
	input  wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b
);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i;
initial for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
assign q_b = 0;
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= mem[address_a];
end
endmodule
