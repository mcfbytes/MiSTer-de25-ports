// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  jupiter_ram_a5.sv -- rtl/dpram.v (an altsyncram) on the DE25-Nano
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

// rtl/dpram.v by name, parameters (in its order: ace.sv sets ADDRWIDTH by position) and ports, on ram_a5.sv's forms.
// Read data one clock after the address. With a MEM_INIT_FILE port A alone exists, which is all the ROM uses.
module dpram #(
	parameter ADDRWIDTH     = 8,
	parameter DATAWIDTH     = 8,
	parameter NUMWORDS      = 1<<ADDRWIDTH,
	parameter MEM_INIT_FILE = ""
) (
	input  wire                 clock,

	input  wire [ADDRWIDTH-1:0] address_a,
	input  wire [DATAWIDTH-1:0] data_a,
	input  wire                 wren_a,
	input  wire                 oe_a_n,
	output wire [DATAWIDTH-1:0] q_a,

	input  wire [ADDRWIDTH-1:0] address_b,
	input  wire [DATAWIDTH-1:0] data_b,
	input  wire                 wren_b,
	input  wire                 oe_b_n,
	output wire [DATAWIDTH-1:0] q_b
);

wire [DATAWIDTH-1:0] out_a;
wire [DATAWIDTH-1:0] out_b;

assign q_a = oe_a_n ? {DATAWIDTH{1'b1}} : out_a;
assign q_b = oe_b_n ? {DATAWIDTH{1'b1}} : out_b;

generate
if (MEM_INIT_FILE != "") begin : g_rom
	a5_spram_sz #(.addr_width(ADDRWIDTH), .data_width(DATAWIDTH), .numwords(NUMWORDS), .mem_init_file(MEM_INIT_FILE)) ram (
		.clock(clock), .address(address_a), .data(data_a), .enable(1'b1), .wren(wren_a), .q(out_a), .cs(1'b1)
	);
	assign out_b = {DATAWIDTH{1'b0}};
end else begin : g_ram
	a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1), .BSIZE(DATAWIDTH)) ram (
		.clock(clock),
		.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(out_a),
		.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(out_b)
	);
end
endgenerate

endmodule

`default_nettype wire
