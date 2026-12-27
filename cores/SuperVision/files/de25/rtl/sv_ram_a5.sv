// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sv_ram_a5.sv -- rtl/bram.vhd's spram and dpram for the Agilex 5
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//============================================================================

`default_nettype none

// Only the ports this core connects, on ram_a5.sv's M20K forms: one clock, no init file, contents zero at power-up.
// A word written is undefined to the other port for one clock; no reader samples it then (de25/NOTES.md, "Block RAM").
module spram #(
	parameter addr_width = 8,
	parameter data_width = 8
) (
	input  wire                  clock,
	input  wire [addr_width-1:0] address,
	input  wire [data_width-1:0] data,
	input  wire                  wren,
	output wire [data_width-1:0] q
);

a5_spram_sz #(.addr_width(addr_width), .data_width(data_width)) ram (
	.clock(clock), .address(address), .data(data), .enable(1'b1), .wren(wren), .q(q), .cs(1'b1)
);

endmodule


// port A reads and writes, port B reads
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
	output wire [data_width-1:0] q_b
);

a5_tdp #(.ABITS(addr_width), .BYTES(1), .BSIZE(data_width)) ram (
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b({data_width{1'b0}}), .wren_b(1'b0), .byteena_b(1'b1), .q_b(q_b)
);

endmodule

`default_nettype wire
