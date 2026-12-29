// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  gba_ram_a5.sv -- one lane of the GBA core's video RAM on the DE25-Nano (Agilex 5)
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

// Port A reads and writes, port B reads. Written as a true dual-port RAM with a port B write that never happens:
// with one write port Quartus Prime Pro builds two copies, 48 M20K more (de25/NOTES.md, "Block RAM").
module gba_a5_vram #(
	parameter AW = 14,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire [AW-1:0] addr_a,
	input  wire [DW-1:0] d_a,
	input  wire          we_a,
	output reg  [DW-1:0] q_a,
	input  wire [AW-1:0] addr_b,
	output reg  [DW-1:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
(* preserve *) reg never = 1'b0;
integer i;

initial begin
	for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;
	q_a = 0;
	q_b = 0;
end

always @(posedge clk) never <= 1'b0;

always @(posedge clk) begin
	if (we_a) begin
		mem[addr_a] <= d_a;
		q_a <= d_a;
	end else q_a <= mem[addr_a];
end

always @(posedge clk) begin
	if (never) begin
		mem[addr_b] <= d_a;
		q_b <= d_a;
	end else q_b <= mem[addr_b];
end

endmodule

`default_nettype wire
