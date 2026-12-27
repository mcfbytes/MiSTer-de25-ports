// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  iecdrv_misc_a5.sv -- the drives' RAMs and synchroniser on Agilex 5, instead of rtl/iec_drive/iecdrv_misc.sv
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

// iecdrv_sync and iecdrv_reset_filter are upstream's text, iecdrv_mem is the C64 port's. Both ports of every RAM run on
// clk_sys (de25/NOTES.md, "Block RAM").

module iecdrv_sync #(parameter WIDTH = 1) 
(
	input                  clk,
	input      [WIDTH-1:0] in,
	output reg [WIDTH-1:0] out
);

reg [WIDTH-1:0] s1,s2;
always @(posedge clk) begin
	s1 <= in;
	s2 <= s1;
	if(s1 == s2) out <= s2;
end

endmodule

// -------------------------------------------------------------------------------

module iecdrv_reset_filter #(parameter WIDTH = 1) 
(
	input              clk,
	input  [WIDTH-1:0] reset,
	input  [WIDTH-1:0] in,
	output             out
);

reg [WIDTH-1:0] active;

assign out = &{in | reset | ~active};

generate
	genvar i;
	for(i=0; i<WIDTH; i=i+1) begin :reset_filter_active
		always @(posedge clk)
			if(reset[i] || !active[i])
				active[i] <= in[i];
	end
endgenerate

endmodule

// -------------------------------------------------------------------------------

// Every use writes on port A and reads on port B, so this is the one form that also takes contents: q_a is 0, and
// data_b and wren_b are not connected. A byte written on the clock it is read is undefined for that clock.
module iecdrv_mem #(parameter DATAWIDTH, ADDRWIDTH, INITFILE=" ")
(
	input                      clock_a,
	input      [ADDRWIDTH-1:0] address_a,
	input      [DATAWIDTH-1:0] data_a,
	input                      wren_a,
	output     [DATAWIDTH-1:0] q_a,

	input                      clock_b,
	input      [ADDRWIDTH-1:0] address_b,
	input      [DATAWIDTH-1:0] data_b,
	input                      wren_b,
	output     [DATAWIDTH-1:0] q_b
);

// as upstream: the address and the write enable one clock late, the data not
reg                 wren_a_d = 1'b0;
reg [ADDRWIDTH-1:0] address_a_d, address_b_d;
always @(posedge clock_a) begin
	wren_a_d    <= wren_a;
	address_a_d <= address_a;
end
always @(posedge clock_b) address_b_d <= address_b;

a5_dpram_difclk #(.addr_width_a(ADDRWIDTH), .data_width_a(DATAWIDTH), .addr_width_b(ADDRWIDTH),
	.data_width_b(DATAWIDTH), .mem_init_file(INITFILE)) ram (
	.clock0(clock_a), .address_a(address_a_d), .data_a(data_a), .enable_a(1'b1), .wren_a(wren_a_d), .q_a(q_a), .cs_a(1'b1),
	.clock1(clock_b), .address_b(address_b_d), .data_b({DATAWIDTH{1'b0}}), .enable_b(1'b1), .wren_b(1'b0), .q_b(q_b),
	.cs_b(1'b1));

endmodule

// -------------------------------------------------------------------------------

// One byte lane of the track buffer. Upstream's altsyncram registers its outputs: read data two clocks after the address,
// a port's own write included. WORDS (1664) is rounded up to the 2048 of one M20K.
module iecdrv_trackmem #(parameter ADDRWIDTH, parameter WORDS, parameter DATAWIDTH=8)
(
	input                      clock_a,
	input      [ADDRWIDTH-1:0] address_a,
	input      [DATAWIDTH-1:0] data_a,
	input                      wren_a,
	output reg [DATAWIDTH-1:0] q_a,

	input                      clock_b,   // not connected: clock_a's net (de25/NOTES.md, "Block RAM")
	input      [ADDRWIDTH-1:0] address_b,
	input      [DATAWIDTH-1:0] data_b,
	input                      wren_b,
	output reg [DATAWIDTH-1:0] q_b
);

wire [DATAWIDTH-1:0] ra, rb;
a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1), .BSIZE(DATAWIDTH)) ram (.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(ra),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(rb));

always @(posedge clock_a) begin
	q_a <= ra;
	q_b <= rb;
end

endmodule
