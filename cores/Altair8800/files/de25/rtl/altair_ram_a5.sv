// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  altair_ram_a5.sv -- a byte RAM for the Altair's memories in M20K (de25/NOTES.md, "Memory plan")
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

// One write port and one read port on one clock. The RAM reads on every clock; q takes the byte only after a clock with
// rd and holds it otherwise, as upstream's `if (rd) data_out <= ram[addr]` does. A read of the byte being written is old.
module altair_ram_a5 #(
	parameter AW = 8
) (
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire    [7:0] wd,
	input  wire          rd,
	input  wire [AW-1:0] ra,
	output wire    [7:0] q
);

(* ramstyle = "M20K" *) reg [7:0] ram [0:2**AW-1];
integer i;
initial for (i = 0; i < 2**AW; i = i + 1) ram[i] = 8'h00;

reg [7:0] m;
always @(posedge clk) begin
	if (we) ram[wa] <= wd;
	m <= ram[ra];
end

reg       rd_d = 1'b0;
reg [7:0] hold = 8'h00;
assign q = rd_d ? m : hold;
always @(posedge clk) begin
	rd_d <= rd;
	hold <= q;
end

endmodule

`default_nettype wire
