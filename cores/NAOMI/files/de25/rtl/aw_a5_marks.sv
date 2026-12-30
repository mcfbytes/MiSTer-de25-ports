// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  aw_a5_marks.sv -- one bit a word, one write and one read port, on the DE25-Nano (Agilex 5)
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

// `if (we) m[wa] <= wd; q <= m[ra];` for 2**AW single bits, clock for clock (a colliding read gives the old bit).
// Kept as words of 16 in quad-port blocks, one read for the write's other bits, one for the port (de25/NOTES.md, "Block RAM").
module aw_a5_marks #(
	parameter AW = 15
) (
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire          wd,
	input  wire [AW-1:0] ra,
	output wire          q
);
// the write a clock on: its word read, the bit changed; the word written last goes past the RAM to both reads
reg           p_we = 1'b0, p_d = 1'b0, wf = 1'b0, rf = 1'b0;
(* preserve_syn_only *) reg [AW-1:0] p_a = {AW{1'b0}};
reg  [15:0]   last = 16'd0;
wire [15:0]   wq, rq;
reg  [3:0]    rb = 4'd0;
wire [15:0]   cur  = wf ? last : wq;
wire [15:0]   next = p_d ? (cur | (16'd1 << p_a[3:0])) : (cur & ~(16'd1 << p_a[3:0]));
always @(posedge clk) begin
	p_we <= we; p_a <= wa; p_d <= wd;
	rb <= ra[3:0];
	wf <= p_we && p_a[AW-1:4] == wa[AW-1:4];
	rf <= p_we && p_a[AW-1:4] == ra[AW-1:4];
	last <= next;
end
aw_a5_qp #(.W(16), .AW(AW-4)) u_qp (.clk(clk), .we(p_we), .wa(p_a[AW-1:4]), .wd(next), .re(1'b1), .ra0(wa[AW-1:4]),
	.ra1(ra[AW-1:4]), .q0(wq), .q1(rq));
wire [15:0] rw = rf ? last : rq;
assign q = rw[rb];
endmodule

`default_nettype wire
