// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  p3do_math_a5.sv -- MADAM's matrix divider and the clock enables on the DE25-Nano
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

// lpm_divide as rtl/3DO/MADAM_mem.sv sets it (64 / 32 bits, signed, LPM_REMAINDERPOSITIVE), over the 12 clocks that MADAM
// gives it: start is high in the clock that loads denom, and quotient is read 12 clocks after that edge.
module p3do_math_div (
	input  wire        clk,
	input  wire        start,
	input  wire [63:0] numer,
	input  wire [31:0] denom,
	output wire [63:0] quotient
);

reg         start_q = 1'b0;
reg  [3:0]  n = 4'd0;                  // iterations left
reg         n_neg = 1'b0, d_neg = 1'b0;
reg [31:0]  d = 32'd0, r = 32'd0;
reg [69:0]  q = 70'd0;                 // the numerator leaves at the top while the quotient enters at the bottom

// seven steps of restoring division; 10 x 7 bits hold the 64-bit numerator below six zeros
reg  [32:0] t;
reg  [31:0] r_n;
reg  [69:0] q_n;
integer i;
always @* begin
	r_n = r;
	q_n = q;
	t   = 33'd0;
	for (i = 0; i < 7; i = i + 1) begin
		t   = {r_n, q_n[69]};
		q_n = {q_n[68:0], (t >= {1'b0, d})};
		r_n = (t >= {1'b0, d}) ? t[31:0] - d : t[31:0];
	end
end

always @(posedge clk) begin
	start_q <= start;
	if (start_q) begin
		n_neg <= numer[63];
		d_neg <= denom[31];
		q     <= {6'd0, numer[63] ? 64'd0 - numer : numer};
		d     <= denom[31] ? 32'd0 - denom : denom;
		r     <= 32'd0;
		n     <= 4'd10;
	end
	else if (n != 4'd0) begin
		q <= q_n;
		r <= r_n;
		n <= n - 4'd1;
	end
end

// the remainder is never negative: a negative numerator that leaves one takes a quotient one further from zero
wire neg = n_neg ^ d_neg;
wire up  = n_neg & (r != 32'd0);
assign quotient = (neg ? ~q[63:0] : q[63:0]) + {63'd0, neg ^ up};

endmodule


// rtl/CEGen.vhd: OUT_CLK pulses of CE in IN_CLK clocks, as even as they come.
module CEGen (
	input  wire        CLK,
	input  wire        RST_N,
	input  wire [31:0] IN_CLK,
	input  wire        IN_CE,
	input  wire [31:0] OUT_CLK,
	output reg         CE
);

reg  [31:0] sum = 32'd0;
wire [31:0] nxt = sum + OUT_CLK;
initial CE = 1'b0;
always @(posedge CLK or negedge RST_N)
	if (!RST_N) begin
		sum <= 32'd0;
		CE  <= 1'b0;
	end
	else begin
		CE <= 1'b0;
		if (IN_CE) begin
			sum <= (nxt >= IN_CLK) ? nxt - IN_CLK : nxt;
			CE  <= (nxt >= IN_CLK);
		end
	end

endmodule

`default_nettype wire
