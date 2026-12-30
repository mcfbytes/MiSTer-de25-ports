// SPDX-License-Identifier: GPL-3.0-or-later
// For the elaboration: de25/rtl/dkong_dpram.vhd in Verilog (its ports and defaults), over de25/rtl/dkong_ram_a5.sv.
`timescale 1ns/1ps
module dpram #(parameter addr_width_g = 8, parameter data_width_g = 8) (
	input  [addr_width_g-1:0] address_a,
	input  [addr_width_g-1:0] address_b = '0,
	input                     clock_a,
	input                     clock_b,
	input  [data_width_g-1:0] data_a = '0,
	input  [data_width_g-1:0] data_b = '0,
	input                     enable_a = 1'b1,
	input                     enable_b = 1'b1,
	input                     wren_a = 1'b0,
	input                     wren_b = 1'b0,
	output [data_width_g-1:0] q_a,
	output [data_width_g-1:0] q_b
);
dkong_dpram_a5 #(.AW(addr_width_g), .DW(data_width_g)) ram (.clock(clock_a),
	.enable_a(enable_a), .wren_a(wren_a), .address_a(address_a), .data_a(data_a), .q_a(q_a),
	.enable_b(enable_b), .wren_b(wren_b), .address_b(address_b), .data_b(data_b), .q_b(q_b));
endmodule
