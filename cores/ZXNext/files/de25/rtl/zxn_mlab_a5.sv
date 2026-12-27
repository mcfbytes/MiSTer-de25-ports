// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  zxn_mlab_a5.sv -- a small RAM with an asynchronous read on the DE25-Nano (Agilex 5)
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

// The write takes its address, data and enable on clk; the read is asynchronous. In MLABs, as altdpram had it.
// The text is the SNES port's snes_a5_mlab, which Quartus Prime Pro 26.3 has built (de25/NOTES.md, "Block RAM").
module zxn_mlab_a5 #(
	parameter AW = 5,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire          we,
	input  wire [DW-1:0] d,
	input  wire [AW-1:0] wa,
	input  wire [AW-1:0] ra,
	output wire [DW-1:0] q
);

(* ramstyle = "MLAB, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;

always @(posedge clk) if (we) mem[wa] <= d;

assign q = mem[ra];

endmodule

`default_nettype wire
