// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  iecdrv_misc_a5.sv -- rtl/iec_drive/iecdrv_misc.sv for the DE25-Nano (Agilex 5, Quartus Prime Pro)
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

// CONTRACT. The same modules, parameters and ports as the original, listed in de25/files_de25.qip in its place, on the
// RAMs of de25/rtl/ram_a5.sv. What a core that copies this file must know:
//   iecdrv_mem     without INITFILE: clock_a and clock_b must be ONE clock (Agilex 5 has no two-clock true dual-port
//                  RAM). With INITFILE (a .mif from the project root): port A only writes, on any clock, q_a is 0,
//                  and port B only reads.
//   iecdrv_bitmem  clock_a and clock_b must be ONE clock. A bit written on port B lands one clock later than upstream's
//                  and uses that clock's read, so two writes on neighbouring clocks to different bytes, or a write of
//                  port A to the same byte between a bit's read and its write, are wrong. The 1541 does neither.
// Ports left open at an instance read as 0. The read delay of every port is upstream's: two clocks from the address.

module iecdrv_sync #(parameter WIDTH = 1)
(
	input  wire             clk,
	input  wire [WIDTH-1:0] in,
	output reg  [WIDTH-1:0] out
);

reg [WIDTH-1:0] s1,s2;
always @(posedge clk) begin
	s1 <= in;
	s2 <= s1;
	if(s1 == s2) out <= s2;
end

endmodule

// -------------------------------------------------------------------------------

module iecdrv_mem #(parameter DATAWIDTH = 8, ADDRWIDTH = 8, INITFILE = " ")
(
	input  wire                 clock_a,
	input  wire [ADDRWIDTH-1:0] address_a,
	input  wire [DATAWIDTH-1:0] data_a,
	input  wire                 wren_a,
	output wire [DATAWIDTH-1:0] q_a,

	input  wire                 clock_b,
	input  wire [ADDRWIDTH-1:0] address_b,
	input  wire [DATAWIDTH-1:0] data_b,
	input  wire                 wren_b,
	output wire [DATAWIDTH-1:0] q_b
);

// upstream delays the address and the write enable by one clock, and not the data
reg                 wren_a_d = 1'b0;
reg [ADDRWIDTH-1:0] address_a_d;
always @(posedge clock_a) begin
	wren_a_d    <= wren_a;
	address_a_d <= address_a;
end

reg                 wren_b_d = 1'b0;
reg [ADDRWIDTH-1:0] address_b_d;
always @(posedge clock_b) begin
	wren_b_d    <= wren_b;
	address_b_d <= address_b;
end

generate
if (INITFILE == " ") begin : plain
	a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1), .BSIZE(DATAWIDTH)) ram (
		.clock(clock_b),
		.address_a(address_a_d), .data_a(data_a), .wren_a(wren_a_d), .byteena_a(1'b1), .q_a(q_a),
		.address_b(address_b_d), .data_b(data_b), .wren_b(wren_b_d), .byteena_b(1'b1), .q_b(q_b)
	);
end else begin : rom
	a5_dpram_difclk #(
		.addr_width_a(ADDRWIDTH), .data_width_a(DATAWIDTH), .addr_width_b(ADDRWIDTH), .data_width_b(DATAWIDTH),
		.mem_init_file(INITFILE)
	) ram (
		.clock0(clock_a), .address_a(address_a_d), .data_a(data_a), .enable_a(1'b1), .wren_a(wren_a_d), .q_a(q_a), .cs_a(1'b1),
		.clock1(clock_b), .address_b(address_b_d), .data_b({DATAWIDTH{1'b0}}), .enable_b(1'b1), .wren_b(1'b0), .q_b(q_b), .cs_b(1'b1)
	);
end
endgenerate

endmodule

// -------------------------------------------------------------------------------

// The track buffer: bytes on port A, single bits on port B. A bit is written by reading its byte, merging and writing back.
module iecdrv_bitmem #(parameter ADDRWIDTH = 13)
(
	input  wire                 clock_a,
	input  wire [ADDRWIDTH-1:0] address_a,
	input  wire           [7:0] data_a,
	input  wire                 wren_a,
	output wire           [7:0] q_a,

	input  wire                 clock_b,
	input  wire [ADDRWIDTH+2:0] address_b,
	input  wire                 data_b,
	input  wire                 wren_b,
	output wire                 q_b
);

reg [ADDRWIDTH-1:0] aa_d;
reg           [7:0] da_d;
reg                 wa_d = 1'b0;
always @(posedge clock_a) begin
	aa_d <= address_a;
	da_d <= data_a;
	wa_d <= wren_a;
end

// _d holds the address the RAM reads at the next clock, _d2 the address its output belongs to
reg [ADDRWIDTH+2:0] ab_d, ab_d2;
reg                 db_d, db_d2;
reg                 wb_d = 1'b0, wb_d2 = 1'b0;
always @(posedge clock_b) begin
	ab_d  <= address_b;
	db_d  <= data_b;
	wb_d  <= wren_b;
	ab_d2 <= ab_d;
	db_d2 <= db_d;
	wb_d2 <= wb_d;
end

wire [7:0] rb;
wire [7:0] merged = (rb & ~(8'd1 << ab_d2[2:0])) | ({7'd0, db_d2} << ab_d2[2:0]);

a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1)) ram (
	.clock(clock_b),
	.address_a(aa_d), .data_a(da_d), .wren_a(wa_d), .byteena_a(1'b1), .q_a(q_a),
	.address_b(wb_d2 ? ab_d2[ADDRWIDTH+2:3] : ab_d[ADDRWIDTH+2:3]), .data_b(merged), .wren_b(wb_d2), .byteena_b(1'b1), .q_b(rb)
);

assign q_b = wb_d2 ? db_d2 : rb[ab_d2[2:0]];

endmodule

`default_nettype wire
