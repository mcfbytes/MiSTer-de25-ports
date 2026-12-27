// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sram_image_a5.sv -- rtl/display/sram_image.v for Agilex 5 (de25/NOTES.md, "Memory plan")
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

// The front panel's picture ROMs: upstream's module name, ports and parameters, and its two clocks from address to q.
// The background (640,000 pixels of 4 bits) is stored as two pixels a byte: 157 M20K, where its own shape takes 313.
module sram_image #(
	parameter ADDR_WIDTH = 8,
	parameter DATA_WIDTH = 8,
	parameter DEPTH      = 256,
	parameter MEMFILE    = ""
) (
	input  wire [ADDR_WIDTH-1:0] address,
	input  wire                  clock,
	output wire [DATA_WIDTH-1:0] q
);

generate
if (DEPTH == 640000) begin : g_bg
	// background_2px.mif: de25/tools/pack_background.py's copy of graphics/background.mif, the even pixel in bits 3:0
	wire [7:0] m;
	reg        lo, oob;
	reg  [3:0] r;
	a5_spram_sz #(.addr_width(19), .data_width(8), .numwords(320000), .mem_init_file("./de25/rtl/background_2px.mif")) rom
	(
		.clock(clock), .address(address[19:1]), .data(8'd0), .enable(1'b1), .wren(1'b0), .q(m), .cs(1'b1)
	);
	always @(posedge clock) begin
		lo  <= address[0];
		oob <= (address >= 20'd640000);           // below the picture: colour 15, black, as front_panel.sv draws there
		r   <= oob ? 4'd15 : lo ? m[7:4] : m[3:0];
	end
	assign q = r;
end else begin : g_rom
	wire [DATA_WIDTH-1:0] m;
	reg  [DATA_WIDTH-1:0] r;
	a5_spram_sz #(.addr_width(ADDR_WIDTH), .data_width(DATA_WIDTH), .numwords(DEPTH), .mem_init_file(MEMFILE)) rom
	(
		.clock(clock), .address(address), .data({DATA_WIDTH{1'b0}}), .enable(1'b1), .wren(1'b0), .q(m), .cs(1'b1)
	);
	always @(posedge clock) r <= m;
	assign q = r;
end
endgenerate

endmodule

`default_nettype wire
