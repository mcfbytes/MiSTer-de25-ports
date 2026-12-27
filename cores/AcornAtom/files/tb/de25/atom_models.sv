// SPDX-License-Identifier: GPL-3.0-or-later
// For tb/de25/atom_elab.sh and atom_ram.sh: Altera's RAM as ram_a5.sv's one-port and two-clock forms use it (what the
// device leaves open reads as X), and the second core PLL, which the framework's de25_stubs.sv does not have.
module altera_syncram #(parameter operation_mode = "", width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 8, widthad_b = 8,
	numwords_b = 256, address_reg_b = "", outdata_reg_a = "", outdata_aclr_a = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_a = "", clock_enable_output_a = "", clock_enable_input_b = "", clock_enable_output_b = "",
	read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "", ram_block_type = "",
	intended_device_family = "", lpm_type = "", init_file = "")
(
	input  wire                 clock0, clock1,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	input  wire                 wren_a,
	output reg  [width_a-1:0]   q_a,
	input  wire [widthad_b-1:0] address_b,
	output wire [width_b-1:0]   q_b
);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= wren_a ? {width_a{1'bx}} : mem[address_a];
end
generate if (operation_mode == "DUAL_PORT") begin : two
	reg [width_b-1:0] q;
	always @(posedge clock1) q <= mem[address_b];
	assign q_b = q;
end else begin : one
	assign q_b = {width_b{1'b0}};
end endgenerate
endmodule

`ifndef ATOM_RAM_TB
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
de25_iopll_model #(.HALF_NS(11.640)) m(.refclk(refclk), .rst(rst), .outclk_0(outclk_0), .locked(locked));
endmodule
`endif
