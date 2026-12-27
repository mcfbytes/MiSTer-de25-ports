// SPDX-License-Identifier: GPL-3.0-or-later
// wd1793.sv's sector buffer on the DE25-Nano: upstream's module name and ports around the framework's a5_tdp, for every
// core with this module. As upstream, a port that writes reads its own new data; the ports never use one byte at once.
module wd1793_dpram #(parameter DATAWIDTH=8, ADDRWIDTH=11)
(
	input	                     clock,

	input	     [ADDRWIDTH-1:0] address_a,
	input	     [DATAWIDTH-1:0] data_a,
	input	                     wren_a,
	output     [DATAWIDTH-1:0] q_a,

	input	     [ADDRWIDTH-1:0] address_b,
	input	     [DATAWIDTH-1:0] data_b,
	input	                     wren_b,
	output     [DATAWIDTH-1:0] q_b
);

a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1), .BSIZE(DATAWIDTH)) ram
(
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);

endmodule
