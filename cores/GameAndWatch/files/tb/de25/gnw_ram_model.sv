// SPDX-License-Identifier: GPL-3.0-or-later
// altera_syncram as de25/rtl/ram_a5.sv makes it of this core's RAMs: one port (the mask store), or a port that writes and
// one that reads on another clock (the packet FIFO). What Agilex 5 leaves undefined reads X here.
`timescale 1ps/1ps
module altera_syncram #(
	parameter operation_mode = "SINGLE_PORT", width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 1, widthad_b = 1,
	parameter numwords_b = 1, address_reg_b = "CLOCK1", outdata_reg_a = "UNREGISTERED", outdata_reg_b = "UNREGISTERED",
	parameter outdata_aclr_a = "NONE", outdata_aclr_b = "NONE", address_aclr_b = "NONE", width_byteena_a = 1,
	parameter clock_enable_input_a = "BYPASS", clock_enable_input_b = "BYPASS", clock_enable_output_a = "BYPASS",
	parameter clock_enable_output_b = "BYPASS", read_during_write_mode_port_a = "DONT_CARE",
	parameter read_during_write_mode_mixed_ports = "DONT_CARE", power_up_uninitialized = "FALSE", init_file = "",
	parameter ram_block_type = "M20K", intended_device_family = "Agilex 5", lpm_type = "altera_syncram"
) (
	input  wire                 clock0,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	input  wire                 wren_a,
	output reg  [width_a-1:0]   q_a,
	input  wire                 clock1,
	input  wire [widthad_b-1:0] address_b,
	output reg  [width_b-1:0]   q_b
);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i;
time    t_wr = 0;
reg [widthad_a-1:0] a_wr = 0;
initial for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
always @(posedge clock0) begin
	if (wren_a) begin mem[address_a] <= data_a; t_wr = $time; a_wr = address_a; end
	q_a <= wren_a ? {width_a{1'bx}} : mem[address_a];
end
generate if (operation_mode == "DUAL_PORT") begin : rd
	// a word written less than 3 ns before the read's edge is not to be relied on
	always @(posedge clock1)
		q_b <= (address_b == a_wr && t_wr != 0 && $time - t_wr < 3000) ? {width_b{1'bx}} : mem[address_b];
end endgenerate
endmodule
