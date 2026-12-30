// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/dpram.vhd on a single-clock M20K form Quartus Prime Pro infers (de25/NOTES.md, "RAMs"). clock_a clocks both ports.
`default_nettype none
module dkong_dpram_a5 #(parameter AW = 8, parameter DW = 8) (
	input  wire          clock,
	input  wire          enable_a,
	input  wire          wren_a,
	input  wire [AW-1:0] address_a,
	input  wire [DW-1:0] data_a,
	output wire [DW-1:0] q_a,
	input  wire          enable_b,
	input  wire          wren_b,
	input  wire [AW-1:0] address_b,
	input  wire [DW-1:0] data_b,
	output wire [DW-1:0] q_b
);
wire [DW-1:0] ra, rb;
a5_tdp #(.ABITS(AW), .BYTES(1), .BSIZE(DW)) ram (
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a & enable_a), .byteena_a(1'b1), .q_a(ra),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b & enable_b), .byteena_b(1'b1), .q_b(rb)
);
// a port whose enable was low keeps its output, which a true dual-port M20K cannot: it is held here
reg          took_a = 1'b0, took_b = 1'b0;
reg [DW-1:0] held_a = '0,   held_b = '0;
always @(posedge clock) begin
	took_a <= enable_a; held_a <= q_a;
	took_b <= enable_b; held_b <= q_b;
end
assign q_a = took_a ? ra : held_a;
assign q_b = took_b ? rb : held_b;
endmodule
`default_nettype wire
