// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  fm7_ram_a5.sv -- the FM-7 core's altsyncram modules on the DE25-Nano (de25/NOTES.md, "Memory")
//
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

// rtl/wd1793_dpram.v's `dpram` around the framework's a5_tdp: same ports, same one-clock read, and a port that writes
// reads its own new data. No user gives a size other than 2**ADDRWIDTH or an init file.
module dpram #(parameter DATAWIDTH=8, ADDRWIDTH=8, NUMWORDS=1<<ADDRWIDTH, MEM_INIT_FILE="")
(
	input                   clock,

	input   [ADDRWIDTH-1:0] address_a,
	input   [DATAWIDTH-1:0] data_a,
	input                   wren_a,
	output  [DATAWIDTH-1:0] q_a,

	input   [ADDRWIDTH-1:0] address_b,
	input   [DATAWIDTH-1:0] data_b,
	input                   wren_b,
	output  [DATAWIDTH-1:0] q_b
);

generate if (NUMWORDS != (1 << ADDRWIDTH) || MEM_INIT_FILE != "") begin : bad
	$error("fm7_ram_a5.sv: dpram has neither a part size nor an init file on this board");
end endgenerate

a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1), .BSIZE(DATAWIDTH)) ram
(
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);

endmodule

// rtl/ram_quartus.v: 64 KB, output register, and rden low holds the word, a write's own data included. The M20K has no such
// enable here, so the RAM reads on every clock and `h` holds.
module ram_quartus
(
	input      [15:0] address,
	input             clock,
	input       [7:0] data,
	input             rden,
	input             wren,
	output reg  [7:0] q
);

wire [7:0] raw;
reg  [7:0] h, wd;
reg        re_d = 1'b0, we_d = 1'b0;
wire [7:0] r = !re_d ? h : we_d ? wd : raw;

always @(posedge clock) begin
	re_d <= rden;
	we_d <= wren;
	wd   <= data;
	h    <= r;
	q    <= r;
end

a5_spram_sz #(.addr_width(16), .data_width(8)) ram
(
	.clock(clock), .address(address), .data(data), .enable(1'b1), .wren(wren), .q(raw), .cs(1'b1)
);

endmodule
