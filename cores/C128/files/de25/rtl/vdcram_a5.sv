// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  vdcram_a5.sv -- the VDC's RAM on Agilex 5, instead of rtl/vdc856x/vdcram.v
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

// One port, data one clock after a read. The output holds while rd is low, writes included: vdc_ramiface stores dao at
// the end of every column, whatever the column did. rd and we are never high together there.
module vdcram #(parameter DATA_WIDTH = 8, parameter ADDRESS_WIDTH = 16)
(
	input  wire                     clk,
	input  wire                     rd,
	input  wire                     we,
	input  wire [ADDRESS_WIDTH-1:0] addr,
	input  wire [DATA_WIDTH-1:0]    dai,
	output wire [DATA_WIDTH-1:0]    dao
);

wire [DATA_WIDTH-1:0] q;
a5_spram_sz #(.addr_width(ADDRESS_WIDTH), .data_width(DATA_WIDTH)) ram (.clock(clk), .address(addr), .data(dai),
	.enable(1'b1), .wren(we), .q(q), .cs(1'b1));

reg                  rd_d = 1'b0;
reg [DATA_WIDTH-1:0] held = '0;
always @(posedge clk) begin
	rd_d <= rd;
	held <= dao;
end
assign dao = rd_d ? q : held;

endmodule

`default_nettype wire
