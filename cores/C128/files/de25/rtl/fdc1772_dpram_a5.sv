// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  fdc1772_dpram_a5.sv -- fdc1772.v's sector buffer on Agilex 5: 8 bits on both ports, one clock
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

// The module of rtl/iec_drive/c1581_fdc1772.v, same ports and delays, on the framework's a5_tdp (ram_a5.sv).

module fdc1772_dpram #(parameter DATAWIDTH=8, ADDRWIDTH=9)
(
	input  wire                 clock,

	input  wire [ADDRWIDTH-1:0] address_a,
	input  wire [DATAWIDTH-1:0] data_a,
	input  wire                 wren_a,
	output wire [DATAWIDTH-1:0] q_a,

	input  wire [ADDRWIDTH-1:0] address_b,
	input  wire [DATAWIDTH-1:0] data_b,
	input  wire                 wren_b,
	output wire [DATAWIDTH-1:0] q_b
);

a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1), .BSIZE(DATAWIDTH)) ram (.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b));

endmodule

`default_nettype wire
