// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  lynx_ram_a5.sv -- the Atari Lynx core's dual-port RAM on the DE25-Nano (Agilex 5)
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

// The inferred core behind de25/rtl/lynx_ram_a5.vhd (de25/NOTES.md, "Block RAM"): one clock, two ports that read and
// write. A port reads its own new data; reading the word the other port writes in that clock is don't care.
module lynx_a5_tdp #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire          en_a,
	input  wire [AW-1:0] addr_a,
	input  wire [DW-1:0] d_a,
	input  wire          we_a,
	output wire [DW-1:0] q_a,
	input  wire          en_b,
	input  wire [AW-1:0] addr_b,
	input  wire [DW-1:0] d_b,
	input  wire          we_b,
	output wire [DW-1:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] raw_a, raw_b;
integer i;

// zero at configuration, as the DE10's (power_up_uninitialized FALSE)
initial begin
	for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;
	raw_a = 0;
	raw_b = 0;
end

wire wr_a = we_a & en_a;
wire wr_b = we_b & en_b;

always @(posedge clk) begin
	if (wr_a) begin
		mem[addr_a] <= d_a;
		raw_a <= d_a;
	end else raw_a <= mem[addr_a];
end

always @(posedge clk) begin
	if (wr_b) begin
		mem[addr_b] <= d_b;
		raw_b <= d_b;
	end else raw_b <= mem[addr_b];
end

// The enables stay outside the array (with live enables Quartus infers no true dual-port RAM): the array reads every
// clock, and the answer to the last enabled clock is held here.
reg          was_a = 0, was_b = 0;
reg [DW-1:0] hold_a = 0, hold_b = 0;

always @(posedge clk) begin
	was_a <= en_a;
	was_b <= en_b;
	if (was_a) hold_a <= raw_a;
	if (was_b) hold_b <= raw_b;
end

assign q_a = was_a ? raw_a : hold_a;
assign q_b = was_b ? raw_b : hold_b;

endmodule

`default_nettype wire
