// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  gamate_ram.sv -- the Gamate core's block RAMs on the DE25-Nano (de25/NOTES.md, "On-chip")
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
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================

`default_nettype none

// rtl/bram.vhd's spram and dpram over the framework's M20K forms (de25/rtl/ram_a5.sv), with the ports this core
// connects. In place of ram_a5.vhd, whose dpram has other generics and ports. Read data one clock after the address.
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

// q in the clock after a write is undefined here and the new data on the DE10: nothing reads it then
a5_spram_sz #(.addr_width(addr_width), .data_width(data_width)) ram(.clock(clock), .address(address), .data(data),
	.enable(1'b1), .wren(wren), .q(q), .cs(1'b1));

endmodule


// port A reads and writes, port B only reads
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

a5_tdp #(.ABITS(addr_width), .BYTES(1), .BSIZE(data_width)) ram(.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b({data_width{1'b0}}), .wren_b(1'b0), .byteena_b(1'b1), .q_b(q_b));

endmodule

`default_nettype wire
