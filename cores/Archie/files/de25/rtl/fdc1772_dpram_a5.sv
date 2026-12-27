// SPDX-License-Identifier: GPL-3.0-or-later
// fdc1772_dpram for the DE25-Nano: the sector buffer of rtl/fdc1772/fdc1772.sv, 16 bits for Main and 8 for the
// controller on one clock. Quartus Prime Pro does not infer a two-port RAM of two widths, so it is two 8-bit
// halves (a5_tdp, de25/rtl/ram_a5.sv). A port reads the byte it writes, as in the original.

module fdc1772_dpram #(parameter ADDRWIDTH=9)
(
	input                  clock,

	input  [ADDRWIDTH-2:0] address_a,
	input           [15:0] data_a,
	input                  wren_a,
	output          [15:0] q_a,

	input  [ADDRWIDTH-1:0] address_b,
	input            [7:0] data_b,
	input                  wren_b,
	output           [7:0] q_b
);

wire [7:0] lo, hi;  reg bsel;
always @(posedge clock) bsel <= address_b[0];
a5_tdp #(.ABITS(ADDRWIDTH-1)) r_lo (.clock(clock),
	.address_a(address_a), .data_a(data_a[7:0]),  .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a[7:0]),
	.address_b(address_b[ADDRWIDTH-1:1]), .data_b(data_b), .wren_b(wren_b & ~address_b[0]), .byteena_b(1'b1), .q_b(lo));
a5_tdp #(.ABITS(ADDRWIDTH-1)) r_hi (.clock(clock),
	.address_a(address_a), .data_a(data_a[15:8]), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a[15:8]),
	.address_b(address_b[ADDRWIDTH-1:1]), .data_b(data_b), .wren_b(wren_b &  address_b[0]), .byteena_b(1'b1), .q_b(hi));
assign q_b = bsel ? hi : lo;

endmodule
