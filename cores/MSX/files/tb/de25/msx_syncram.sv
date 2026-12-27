// SPDX-License-Identifier: GPL-3.0-or-later
// altera_syncram for msx_lint.sh and msx_boot.sh, in the two forms de25/rtl/ram_a5.sv uses: SINGLE_PORT, and DUAL_PORT
// (port A writes on clock0, port B reads on clock1, equal widths). init_file is not read. msx_ram.sh has its own, stricter one.
module altera_syncram #(
	parameter operation_mode = "SINGLE_PORT", width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1, widthad_b = 1, numwords_b = 2,
	parameter address_reg_b = "CLOCK1", outdata_reg_a = "UNREGISTERED", outdata_aclr_a = "NONE", outdata_reg_b = "UNREGISTERED", outdata_aclr_b = "NONE",
	parameter clock_enable_input_a = "BYPASS", clock_enable_output_a = "BYPASS", clock_enable_input_b = "BYPASS", clock_enable_output_b = "BYPASS",
	parameter read_during_write_mode_port_a = "DONT_CARE", read_during_write_mode_mixed_ports = "DONT_CARE", power_up_uninitialized = "FALSE",
	parameter init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = ""
) (
	input  wire clock0, clock1, wren_a,
	input  wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, output reg [width_a-1:0] q_a,
	input  wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b
);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= mem[address_a];
end
generate if (operation_mode == "DUAL_PORT") begin : two
	if (width_a != width_b || numwords_a != numwords_b) $error("msx_syncram: ports of different widths");
	reg [width_b-1:0] q;
	always @(posedge clock1) q <= mem[address_b];
	assign q_b = q;
end else begin : one
	assign q_b = '0;
end endgenerate
endmodule
