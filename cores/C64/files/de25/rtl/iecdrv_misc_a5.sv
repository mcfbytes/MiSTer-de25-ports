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

// iecdrv_sync and iecdrv_bitmem64 are upstream's text. The others keep upstream's ports and delays on the framework's
// M20K forms (ram_a5.sv). Both ports run on clk_sys everywhere (de25/NOTES.md, "Block RAM").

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

// One byte lane of the track buffer: bytes on port A, bits on port B. A bit write reads its byte and writes it back one
// clock later. A byte that port A writes meanwhile is kept (fwd, wb_ok; de25/NOTES.md, "Track buffer").
module iecdrv_bitmem #(parameter ADDRWIDTH)
(
	input                      clock_a,
	input      [ADDRWIDTH-1:0] address_a,
	input                [7:0] data_a,
	input                      wren_a,
	output               [7:0] q_a,

	input                      clock_b,
	input      [ADDRWIDTH+2:0] address_b,
	input                      data_b,
	input                      wren_b,
	output                     q_b
);

localparam A = ADDRWIDTH;

reg [A-1:0] aa_d;
reg   [7:0] da_d;
reg         wa_d = 1'b0;
reg [A+2:0] ab_d, ab_d2;
reg         db_d, db_d2;
reg         wb_d = 1'b0, wb_d2 = 1'b0;
always @(posedge clock_a) begin
	aa_d <= address_a;
	da_d <= data_a;
	wa_d <= wren_a;
end
always @(posedge clock_b) begin
	ab_d  <= address_b;
	db_d  <= data_b;
	wb_d  <= wren_b;
	ab_d2 <= ab_d;
	db_d2 <= db_d;
	wb_d2 <= wb_d;
end

reg       fwd = 1'b0;
reg [7:0] fwd_d;
always @(posedge clock_b) begin
	fwd   <= wa_d & (aa_d == ab_d[A+2:3]);
	fwd_d <= da_d;
end

wire [7:0] rb;
wire [7:0] base   = fwd ? fwd_d : rb;
wire [7:0] merged = (base & ~(8'd1 << ab_d2[2:0])) | ({7'd0, db_d2} << ab_d2[2:0]);
wire       wb_ok  = wb_d2 & ~(wa_d & (aa_d == ab_d2[A+2:3]));

a5_tdp #(.ABITS(A), .BYTES(1)) ram (.clock(clock_b),
	.address_a(aa_d), .data_a(da_d), .wren_a(wa_d), .byteena_a(1'b1), .q_a(q_a),
	.address_b(wb_d2 ? ab_d2[A+2:3] : ab_d[A+2:3]), .data_b(merged), .wren_b(wb_ok), .byteena_b(1'b1), .q_b(rb));

assign q_b = wb_d2 ? db_d2 : rb[ab_d2[2:0]];

endmodule

module iecdrv_bitmem64 #(parameter ADDRWIDTH)
(
	input	                     clock_a,
	input	     [ADDRWIDTH-1:0] address_a,
	input	              [63:0] data_a,
	input	                     wren_a,
	output wire          [63:0] q_a,

	input	                     clock_b,
	input	     [ADDRWIDTH+5:0] address_b,
	input	                     data_b,
	input	                     wren_b,
	output wire                 q_b
);

wire [7:0] q_a_bytes[8];
wire q_b_bits[8];

genvar i;
generate
	for(i=0; i<8; i=i+1) begin : rams
		iecdrv_bitmem #(ADDRWIDTH) bitmem (
			.clock_a(clock_a),
			.address_a(address_a),
			.data_a(data_a[i*8 +: 8]),
			.wren_a(wren_a),
			.q_a(q_a_bytes[i]),

			.clock_b(clock_b),
			.address_b({address_b[ADDRWIDTH+5:6], address_b[2:0]}),
			.data_b(data_b),
			.wren_b(wren_b & (address_b[5:3] == i[2:0])),
			.q_b(q_b_bits[i])
		);
	end
endgenerate

assign q_a = {q_a_bytes[7], q_a_bytes[6], q_a_bytes[5], q_a_bytes[4],
              q_a_bytes[3], q_a_bytes[2], q_a_bytes[1], q_a_bytes[0]};

reg [2:0] b_sel_d, b_sel_d2;
always @(posedge clock_b) begin
	b_sel_d <= address_b[5:3];
	b_sel_d2 <= b_sel_d;
end

assign q_b = q_b_bits[b_sel_d2];

endmodule

// -------------------------------------------------------------------------------

// The flush buffer, one 64-bit RAM: c1541_track.sv fills it and reads it at different times, so q on a write is unused.
module iecdrv_bitmem64SP #(parameter ADDRWIDTH)
(
	input                      clock_a,
	input      [ADDRWIDTH-1:0] address_a,
	input               [63:0] data_a,
	input                      wren_a,
	output              [63:0] q_a
);

reg                 wren_a_d = 1'b0;
reg [ADDRWIDTH-1:0] address_a_d;
reg          [63:0] data_a_d;
always @(posedge clock_a) begin
	wren_a_d    <= wren_a;
	address_a_d <= address_a;
	data_a_d    <= data_a;
end

wire [63:0] qa_nc;
a5_dpram_difclk #(.addr_width_a(ADDRWIDTH), .data_width_a(64), .addr_width_b(ADDRWIDTH), .data_width_b(64)) ram (
	.clock0(clock_a), .address_a(address_a_d), .data_a(data_a_d), .enable_a(1'b1), .wren_a(wren_a_d), .q_a(qa_nc), .cs_a(1'b1),
	.clock1(clock_a), .address_b(address_a_d), .data_b(64'd0), .enable_b(1'b1), .wren_b(1'b0), .q_b(q_a), .cs_b(1'b1));

endmodule
