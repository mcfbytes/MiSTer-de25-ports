// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  vram_read_cross.sv -- reads from the video clock into a RAM on another clock
//  (de25/NOTES.md, "Video memory")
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

// CONTRACT. One read may start in every clk_video clock. A read asked for in clock N (req high, taken at N's end)
// is on q_second in clock N+2 and on q_third from clock N+3 until the next read's data. clk_ram may have any phase,
// also a moving one, but 2 clk_video periods must exceed 5 clk_ram periods plus the bounds in PCXT-EGA_DE25.sdc.
// ram_addr goes to a RAM on clk_ram whose data comes one clock later (a5_tdp).
module vram_read_cross #(
	parameter AW = 16,
	parameter DW = 8
) (
	input  wire          clk_video,
	input  wire          req,
	input  wire [AW-1:0] addr,
	output wire [DW-1:0] q_second,
	output reg  [DW-1:0] q_third = {DW{1'b0}},

	input  wire          clk_ram,
	output reg  [AW-1:0] ram_addr = {AW{1'b0}},
	input  wire [DW-1:0] ram_q
);

// clk_video: two address slots in turn. turn flips with each read and names the slot it went to.
reg          turn  = 1'b0;
reg          shown = 1'b0;
reg [AW-1:0] slot0 = {AW{1'b0}};
reg [AW-1:0] slot1 = {AW{1'b0}};

always @(posedge clk_video) begin
	if (req) begin
		turn <= ~turn;
		if (turn) slot0 <= addr;
		else      slot1 <= addr;
	end
	shown   <= turn;
	q_third <= q_second;
end

// clk_ram: a slot is read only after its turn has passed two flops, so it is still. It is written again two reads later.
(* preserve, altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] turn_s = 2'b00;
reg          turn_d = 1'b0;
reg          a_v = 1'b0, a_slot = 1'b0;    // ram_addr is loaded
reg          q_v = 1'b0, q_slot = 1'b0;    // ram_q is its data
reg [DW-1:0] hold0 = {DW{1'b0}};
reg [DW-1:0] hold1 = {DW{1'b0}};

wire hit = turn_s[1] ^ turn_d;

always @(posedge clk_ram) begin
	turn_s <= {turn_s[0], turn};
	turn_d <= turn_s[1];
	if (hit) ram_addr <= turn_s[1] ? slot1 : slot0;
	a_v    <= hit;
	a_slot <= turn_s[1];
	q_v    <= a_v;
	q_slot <= a_slot;
	if (q_v) begin
		if (q_slot) hold1 <= ram_q;
		else        hold0 <= ram_q;
	end
end

assign q_second = shown ? hold1 : hold0;

endmodule

`default_nettype wire
