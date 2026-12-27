// SPDX-License-Identifier: GPL-3.0-or-later
// CONTRACT. rtl/memory.sv's `bios` for Agilex 5, whose altsyncram Quartus Prime Pro rejects: 128 KB, one address for write and
// read, q one clock after the address, undefined in the clock of a write as upstream's. The .mif is found from the project root.
`default_nettype none

module bios
(
	input  wire        clock,
	input  wire [15:0] data,
	input  wire [15:0] address,
	input  wire        wren,
	output wire [15:0] q
);

a5_spram_sz #(.addr_width(16), .data_width(16), .mem_init_file("rtl/bios.mif")) ram
(
	.clock(clock), .address(address), .data(data), .enable(1'b1), .wren(wren), .q(q), .cs(1'b1)
);

endmodule

`default_nettype wire
