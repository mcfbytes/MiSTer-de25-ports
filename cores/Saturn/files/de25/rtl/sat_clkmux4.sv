// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sat_clkmux4.sv -- glitch-free selector of four clocks, with an off state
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

// One of the Saturn core's clocks from the four rates' PLLs (de25/rtl/pll.sv). Each input has three flops, the last on
// its falling edge, and starts only once the other three are off. `sel` moves only while `off` is seen high.

module sat_clkmux4
(
	input  wire [3:0] inclk,
	input  wire [1:0] sel,
	input  wire       ena,
	output wire       outclk,
	output wire       off         // no input drives the output (any domain: synchronise it)
);

(* preserve, dont_replicate *) reg [3:0] e0 = 4'd0;
(* preserve, dont_replicate *) reg [3:0] e1 = 4'd0;
(* preserve, dont_replicate *) reg [3:0] e2 = 4'd0;
(* keep *) wire [3:0] g;

genvar i;
generate
for (i = 0; i < 4; i = i + 1) begin : g_in
	localparam [3:0] ME = 4'd1 << i;
	wire want = ena & (sel == i[1:0]) & ~|(e2 & ~ME);
	always @(posedge inclk[i]) begin e0[i] <= want; e1[i] <= e0[i] & want; end
	always @(negedge inclk[i]) e2[i] <= e1[i];
	assign g[i] = inclk[i] & e2[i];
end
endgenerate

assign off = ~|{e2, e1, e0};

// the clock network's buffer, as Altera's own generated selector names it
GLOBAL clkbuf(.in(|g), .out(outclk));

endmodule

`default_nettype wire
