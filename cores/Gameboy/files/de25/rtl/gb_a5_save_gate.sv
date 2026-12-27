// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  gb_a5_save_gate.sv -- the save file's SDRAM slot on the DE25-Nano (de25/README.md)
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

// The core starts an SDRAM read (cpu_rd rises) in every CPU cycle: each 16 clk_sys in double speed, 32 at normal speed.
// save_ok is high FROM..TO clocks after that, modulo 16: a save access is over before the CPU's next one is due.
module gb_a5_save_gate #(
	parameter [3:0] FROM = 4'd6,
	parameter [3:0] TO   = 4'd9
) (
	input  wire clk,
	input  wire cpu_rd,
	output reg  save_ok
);

reg       rd_d = 0;
reg [3:0] phase = 0;
initial save_ok = 0;

always @(posedge clk) begin
	rd_d  <= cpu_rd;
	phase <= (cpu_rd & ~rd_d) ? 4'd1 : phase + 4'd1;
	save_ok <= (phase >= FROM) && (phase <= TO);
end

endmodule

`default_nettype wire
