// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  md_hold.sv -- the machine stops using the cartridge bus while the clocks change (de25/NOTES.md, "Region switch")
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

// hold (any domain) becomes hold_s, which MegaDrive.sv treats as "Pause When OSD is Open": the Z80 and then the 68000
// give up their buses. `stopped` is up once nobody has touched the cartridge bus for QUIET clocks since then.

module md_hold #(parameter QUIET = 1023)
(
	input  wire clk,            // clk_md
	input  wire hold,
	output wire hold_s,

	input  wire md_reset,       // the machine is in reset (a download, a save being loaded)
	input  wire bus_req,        // dma_68k_req: the 68000 has been asked for its bus, the Z80 has given up its own
	input  wire cart_dma,
	input  wire cart_oe,
	input  wire cart_lwr,
	input  wire cart_uwr,
	output reg  stopped = 1'b0
);

reg [1:0] hs = 2'b00;
always @(posedge clk) hs <= {hs[0], hold};
assign hold_s = hs[1];

reg [9:0] quiet = 10'd0;
always @(posedge clk) begin
	if (~hs[1] | ~(md_reset | bus_req) | cart_dma | cart_oe | cart_lwr | cart_uwr) quiet <= 10'd0;
	else if (quiet != QUIET[9:0]) quiet <= quiet + 10'd1;
	stopped <= hs[1] & (quiet == QUIET[9:0]);
end

endmodule

`default_nettype wire
