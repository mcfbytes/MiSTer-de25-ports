// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  vz_sector_ram_a5.sv -- the sector data of vz_floppy.sv's two drives on the DE25-Nano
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

// 163,840 bytes with two ports that read and write on one clock; a port's own write shows the new data. Two of the
// framework's RAMs, 128 KB and 32 KB, are 80 M20K; one of 18 address bits would be 128. Addresses stay below 163,840.
module vz_sector_ram (
	input  wire        clock,
	input  wire [17:0] address_a,
	input  wire  [7:0] data_a,
	input  wire        wren_a,
	output wire  [7:0] q_a,
	input  wire [17:0] address_b,
	input  wire  [7:0] data_b,
	input  wire        wren_b,
	output wire  [7:0] q_b
);

wire [7:0] q_a0, q_a1, q_b0, q_b1;
reg        hi_a, hi_b;                 // the half each port's data comes from, one clock after the address, as the data

always @(posedge clock) begin
	hi_a <= address_a[17];
	hi_b <= address_b[17];
end
assign q_a = hi_a ? q_a1 : q_a0;
assign q_b = hi_b ? q_b1 : q_b0;

a5_tdp #(.ABITS(17)) lo (
	.clock(clock),
	.address_a(address_a[16:0]), .data_a(data_a), .wren_a(wren_a & ~address_a[17]), .byteena_a(1'b1), .q_a(q_a0),
	.address_b(address_b[16:0]), .data_b(data_b), .wren_b(wren_b & ~address_b[17]), .byteena_b(1'b1), .q_b(q_b0)
);

a5_tdp #(.ABITS(15)) hi (
	.clock(clock),
	.address_a(address_a[14:0]), .data_a(data_a), .wren_a(wren_a & address_a[17]), .byteena_a(1'b1), .q_a(q_a1),
	.address_b(address_b[14:0]), .data_b(data_b), .wren_b(wren_b & address_b[17]), .byteena_b(1'b1), .q_b(q_b1)
);

endmodule

`default_nettype wire
