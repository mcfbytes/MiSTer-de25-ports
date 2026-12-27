// SPDX-License-Identifier: GPL-3.0-or-later
// Bench models of the vendor blocks the PDP-1 core uses: altera_syncram as de25/rtl/ram_a5.sv makes it and, with PDP1_M10K,
// altsyncram, altshift_taps and lpm_divide as src/memory.v makes them. PDP1_HEX is the directory of the .mif files as hex.
`timescale 1ps/1ps
`ifndef PDP1_HEX
`define PDP1_HEX "."
`endif

// one port, or port A writes and port B reads, no output register. A read of the word being written gives its complement:
// the device's answer is undefined there, so nothing may use it.
module altera_syncram #(
	parameter operation_mode = "SINGLE_PORT", width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 1, widthad_b = 1,
	parameter numwords_b = 2, address_reg_b = "CLOCK1", outdata_reg_a = "", outdata_reg_b = "", outdata_aclr_a = "",
	parameter outdata_aclr_b = "", clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "",
	parameter clock_enable_output_b = "", read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "",
	parameter power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = ""
) (
	input  wire                 clock0, clock1, wren_a,
	input  wire [widthad_a-1:0] address_a,
	input  wire [widthad_b-1:0] address_b,
	input  wire   [width_a-1:0] data_a,
	output reg    [width_a-1:0] q_a,
	output reg    [width_b-1:0] q_b
);
reg [width_a-1:0] mem [0:2**widthad_a-1];
integer i;
initial begin
	for (i = 0; i < 2**widthad_a; i = i + 1) mem[i] = 0;
	if (init_file != "") $readmemh({`PDP1_HEX, "/", init_file, ".hex"}, mem);
end
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= wren_a ? ~data_a : mem[address_a];
end
generate if (operation_mode == "DUAL_PORT") begin : dual
	always @(posedge clock1) q_b <= (wren_a && address_a == address_b) ? ~data_a : mem[address_b];
end else begin : single
	always_comb q_b = 0;
end endgenerate
endmodule

`ifdef PDP1_M10K
// registered inputs, registered outputs, one clock; each port reads its own new data and the other port's old data
module altsyncram #(
	parameter operation_mode = "", width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 8, widthad_b = 8, numwords_b = 256,
	parameter address_aclr_a = "", address_aclr_b = "", address_reg_b = "", clock_enable_input_a = "", clock_enable_input_b = "",
	parameter clock_enable_output_a = "", clock_enable_output_b = "", indata_reg_b = "", init_file = "", lpm_hint = "",
	parameter intended_device_family = "", lpm_type = "", outdata_aclr_a = "", outdata_aclr_b = "", outdata_reg_a = "",
	parameter outdata_reg_b = "", power_up_uninitialized = "", ram_block_type = "", read_during_write_mode_mixed_ports = "",
	parameter read_during_write_mode_port_a = "", read_during_write_mode_port_b = "", width_byteena_a = 1, width_byteena_b = 1,
	parameter wrcontrol_wraddress_reg_b = ""
) (
	input  wire [widthad_a-1:0] address_a, input wire [widthad_b-1:0] address_b,
	input  wire clock0, clock1, aclr0, aclr1, addressstall_a, addressstall_b, byteena_a, byteena_b,
	input  wire clocken0, clocken1, clocken2, clocken3, rden_a, rden_b, wren_a, wren_b,
	input  wire [width_a-1:0] data_a, input wire [width_b-1:0] data_b,
	output reg  [width_a-1:0] q_a, output reg [width_b-1:0] q_b, output wire [2:0] eccstatus
);
// every word the address can name: the block has them, also where numwords says fewer
reg [width_a-1:0] mem [0:2**widthad_a-1];
reg [width_a-1:0] ra = 0;
reg [width_b-1:0] rb = 0;
integer i;
assign eccstatus = 0;
initial begin
	for (i = 0; i < 2**widthad_a; i = i + 1) mem[i] = 0;
	if (init_file != "") $readmemh({`PDP1_HEX, "/", init_file, ".hex"}, mem);
end
generate if (operation_mode == "ROM") begin : rom
	always @(posedge clock0) begin
		ra <= mem[address_a];
		q_a <= ra;
	end
	always_comb q_b = 0;
end else begin : ram
	wire wb = operation_mode == "BIDIR_DUAL_PORT" && wren_b;
	always @(posedge clock0) begin
		if (wren_a) mem[address_a] <= data_a;
		if (wb) mem[address_b] <= data_b;
		ra  <= wren_a ? data_a : mem[address_a];
		rb  <= wb ? data_b : mem[address_b];
		q_a <= ra;
		q_b <= rb;
	end
end endgenerate
endmodule

// a plain register chain; taps[width-1:0] is the first tap, the last tap is shiftout
module altshift_taps #(
	parameter width = 8, tap_distance = 16, number_of_taps = 1, intended_device_family = "", lpm_hint = "", lpm_type = ""
) (
	input  wire clock, aclr, clken, sclr,
	input  wire [width-1:0] shiftin,
	output wire [width-1:0] shiftout,
	output reg  [width*number_of_taps-1:0] taps
);
localparam L = tap_distance * number_of_taps;
reg [width-1:0] c [0:L-1];
integer i, k, p = 0;                                               // c[p] is the newest word
initial for (i = 0; i < L; i = i + 1) c[i] = 0;
initial taps = 0;
always @(posedge clock) begin
	p = p == 0 ? L - 1 : p - 1;
	c[p] = shiftin;
	for (k = 0; k < number_of_taps; k = k + 1) taps[width*k +: width] <= c[(p + (k + 1) * tap_distance - 1) % L];
end
assign shiftout = taps[width*number_of_taps-1 -: width];
endmodule

module lpm_divide #(
	parameter lpm_widthn = 8, lpm_widthd = 8, lpm_drepresentation = "", lpm_nrepresentation = "", lpm_hint = "", lpm_type = ""
) (
	input  wire clock, clken, aclr,
	input  wire [lpm_widthn-1:0] numer,
	input  wire [lpm_widthd-1:0] denom,
	output wire [lpm_widthn-1:0] quotient,
	output wire [lpm_widthd-1:0] remain
);
assign quotient = denom == 0 ? 0 : numer / denom;
wire [lpm_widthn-1:0] r = denom == 0 ? 0 : numer % denom;
assign remain = r[lpm_widthd-1:0];
endmodule
`endif
