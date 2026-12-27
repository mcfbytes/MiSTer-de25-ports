// SPDX-License-Identifier: GPL-3.0-or-later
// A stand-in for de25/rtl/ram_a5.sv's a5_tdp in pcw_vram.sh and pcw_lock.sh: where one port reads the word that the other
// writes, M20K's answer is undefined, and here it is a random byte.
`timescale 1ns/1ps
module a5_tdp #(parameter ABITS = 8, BYTES = 1, BSIZE = 8, INIT = " ") (
	input wire clock, input wire [ABITS-1:0] address_a, input wire [BYTES*BSIZE-1:0] data_a, input wire wren_a,
	input wire [BYTES-1:0] byteena_a, output reg [BYTES*BSIZE-1:0] q_a,
	input wire [ABITS-1:0] address_b, input wire [BYTES*BSIZE-1:0] data_b, input wire wren_b,
	input wire [BYTES-1:0] byteena_b, output reg [BYTES*BSIZE-1:0] q_b);
reg [BYTES*BSIZE-1:0] mem [0:2**ABITS-1];
wire same = address_a == address_b;
always @(posedge clock) begin
	if (wren_a) mem[address_a] <= data_a;
	if (wren_b) mem[address_b] <= data_b;
	q_a <= wren_a ? data_a : wren_b && same ? $random : mem[address_a];
	q_b <= wren_b ? data_b : wren_a && same ? $random : mem[address_b];
end
endmodule
