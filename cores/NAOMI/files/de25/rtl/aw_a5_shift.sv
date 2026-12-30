// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  aw_a5_shift.sv -- shifts right in a DSP block (Agilex 5): x times one bit of 2^K .. 2^0, instead of a multiplexer tree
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

// y = x >>> s of a signed x of up to 26 bits, for every s
module aw_a5_sar #(
	parameter W = 24,
	parameter S = 5
) (
	input  wire [W-1:0] x,
	input  wire [S-1:0] s,
	output wire [W-1:0] y
);
reg [26:0] m;
integer i;
always @(*) begin
	for (i = 1; i < 27; i = i + 1) m[i] = 25 - i >= 0 && s == 25 - i;
	m[0] = s >= 25;
end
(* multstyle = "dsp" *) wire signed [53:0] p = $signed({{(27-W){x[W-1]}}, x}) * $signed(m);
assign y = p[25 +: W];
endmodule


// y = x >> s of an unsigned x of up to 28 bits, for every s: bit 27 beside the block
module aw_a5_shr #(
	parameter W = 28,
	parameter S = 5
) (
	input  wire [W-1:0] x,
	input  wire [S-1:0] s,
	output wire [W-1:0] y
);
wire [27:0] xx = x;
reg  [26:0] m;
integer i;
always @(*) for (i = 0; i < 27; i = i + 1) m[i] = s == 26 - i;
(* multstyle = "dsp" *) wire [53:0] p = xx[26:0] * m;
wire [27:0] r = {1'b0, p[52:26]} | ({28{xx[27]}} & {m, s == 27});
assign y = r[W-1:0];
endmodule

`default_nettype wire
