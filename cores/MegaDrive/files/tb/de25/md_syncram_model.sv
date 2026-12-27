// SPDX-License-Identifier: GPL-3.0-or-later
// altera_syncram as de25/rtl/md_ram_a5.sv uses it (one port, byte enables, DONT_CARE: the read of a write clock is X, or
// a wrong word in a two-state simulator), for tb/de25/md_ram.sh, md_machine.sh and md_elab.sh.
`timescale 1ns/1ps
module altera_syncram #(
	parameter operation_mode = "", width_a = 8, widthad_a = 8, numwords_a = 256, width_byteena_a = 1, byte_size = 8,
	outdata_reg_a = "", outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "",
	read_during_write_mode_port_a = "", power_up_uninitialized = "", ram_block_type = "", intended_device_family = "", lpm_type = ""
) (
	input  wire                       clock0,
	input  wire [widthad_a-1:0]       address_a,
	input  wire [width_a-1:0]         data_a,
	input  wire [width_byteena_a-1:0] byteena_a,
	input  wire                       wren_a,
	output reg  [width_a-1:0]         q_a
);
reg [width_a-1:0] m [0:numwords_a-1];
integer i;
initial begin q_a = 0; for (i = 0; i < numwords_a; i = i + 1) m[i] = 0; end
wire [width_a-1:0] cur = m[address_a];
reg  [width_a-1:0] nxt;
integer b;
always @* begin
	nxt = cur;
	for (b = 0; b < width_byteena_a; b = b + 1) if (byteena_a[b]) nxt[b*byte_size +: byte_size] = data_a[b*byte_size +: byte_size];
end
always @(posedge clock0) begin
	if (wren_a) m[address_a] <= nxt;
	q_a <= wren_a ? {width_a{1'bx}} : cur;
end
endmodule
