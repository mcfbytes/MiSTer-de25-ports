// SPDX-License-Identifier: GPL-3.0-or-later
// `dpram` for the DE25-Nano: rtl/common/bram.vhd's entity (altsyncram "Cyclone V", refused by Quartus Prime Pro) over
// the framework's a5_tdp. rtl/common/ide.v is its only user: one clock, both ports write, no initial contents.

`default_nettype none

module dpram #(
	parameter addr_width = 8,
	parameter data_width = 8
) (
	input  wire                  clock,
	input  wire [addr_width-1:0] address_a,
	input  wire [data_width-1:0] data_a,
	input  wire                  wren_a,
	output wire [data_width-1:0] q_a,
	input  wire [addr_width-1:0] address_b,
	input  wire [data_width-1:0] data_b,
	input  wire                  wren_b,
	output wire [data_width-1:0] q_b
);

a5_tdp #(.ABITS(addr_width), .BYTES(1), .BSIZE(data_width)) ram (
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);

endmodule

`default_nettype wire
