// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  de25_ev.sv -- one-clock events in place of derived clocks (de25/NOTES.md, "Clocks")
//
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

// `s` is a level out of registers on clk's rising edge. `rise`/`fall` are high for the half clock before the falling
// edge of clk that follows its change: what upstream clocks with `s` stands on `negedge clk` with this as its enable.
module de25_ev
(
	input  wire clk,
	input  wire s,
	output wire rise,
	output wire fall
);

reg d = 1'b0;
always @(negedge clk) d <= s;
assign rise = s & ~d;
assign fall = ~s & d;

endmodule

`default_nettype wire
