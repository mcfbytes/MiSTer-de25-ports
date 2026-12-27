// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/apple2_disk/dpram.vhd on the DE25-Nano: its name, generics and ports (floppy_track.sv sets them by position) around
// the framework's a5_tdp. One clock: clock_b is clock_a's net. No enables: nothing connects them, and upstream's default is on.
module dpram #(parameter addr_width_g=8, data_width_g=8)
(
	input  wire                    clock_a,
	input  wire                    clock_b,

	input  wire [addr_width_g-1:0] address_a,
	input  wire [data_width_g-1:0] data_a,
	input  wire                    wren_a,
	output wire [data_width_g-1:0] q_a,

	input  wire [addr_width_g-1:0] address_b,
	input  wire [data_width_g-1:0] data_b,
	input  wire                    wren_b,
	output wire [data_width_g-1:0] q_b
);

a5_tdp #(.ABITS(addr_width_g), .BYTES(1), .BSIZE(data_width_g)) ram
(
	.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);

endmodule
