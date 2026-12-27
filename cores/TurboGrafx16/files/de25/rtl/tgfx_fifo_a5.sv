// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  tgfx_fifo_a5.sv -- the TurboGrafx-16 core's FIFOs on the DE25-Nano, no megafunctions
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

// tb/de25/tgfx_ram.sh defines TGFX_A5_RDW_X: an array read of the word written in that clock then reads X.
// Both FIFOs show the oldest word on q while empty is low (lpm_showahead ON) and refuse a write when full and a read
// when empty. empty and full match Intel's model on every clock (tb/de25/tgfx_fifo.sh); q is not defined while empty.

// DC 0: a word shows one clock after its write (scfifo). DC 1: three clocks, and a read frees its word for the
// write side two clocks later (dcfifo with both clocks the same: its pointers cross through synchronisers).
module tgfx_a5_fifo #(
	parameter WIDTH  = 8,
	parameter WIDTHU = 9,
	parameter WORDS  = 490,
	parameter DC     = 0
) (
	input  wire             clock,
	input  wire             aclr,
	input  wire             sclr,
	input  wire [WIDTH-1:0] data,
	input  wire             wrreq,
	input  wire             rdreq,
	output wire [WIDTH-1:0] q,
	output wire             empty,
	output wire             full
);

reg [WIDTHU:0]   rcnt = 0;      // words the read side can show
reg [WIDTHU:0]   wcnt = 0;      // words the write side counts
reg [WIDTHU-1:0] wr_ptr = 0, rd_ptr = 0;
reg              shown = 0, full_q = 0;
reg  [2:0]       vw_q = 0;
reg  [1:0]       vr_q = 0;

localparam [WIDTHU:0] FULL = WORDS;

wire vr   = rdreq & shown;
wire vw   = wrreq & ~full_q;
wire vw_r = DC ? vw_q[2] : vw_q[0];
wire vr_w = DC ? vr_q[1] : vr;
wire [WIDTHU-1:0] rd_next = sclr ? {WIDTHU{1'b0}} : vr ? rd_ptr + 1'd1 : rd_ptr;
wire [WIDTHU:0]   rleft = rcnt + {{WIDTHU{1'b0}}, vw_r} - {{WIDTHU{1'b0}}, vr};
wire [WIDTHU:0]   wnext = wcnt + {{WIDTHU{1'b0}}, vw} - {{WIDTHU{1'b0}}, vr_w};

always @(posedge clock or posedge aclr) begin
	if (aclr) begin
		rcnt   <= 0;
		wcnt   <= 0;
		wr_ptr <= 0;
		rd_ptr <= 0;
		shown  <= 0;
		full_q <= 0;
		vw_q   <= 0;
		vr_q   <= 0;
	end
	else begin
		rd_ptr <= rd_next;
		if (sclr) begin
			rcnt   <= 0;
			wcnt   <= 0;
			wr_ptr <= 0;
			shown  <= 0;
			full_q <= 0;
			vw_q   <= 0;
			vr_q   <= 0;
		end
		else begin
			vw_q   <= {vw_q[1:0], vw};
			vr_q   <= {vr_q[0], vr};
			rcnt   <= rleft;
			wcnt   <= wnext;
			if (vw) wr_ptr <= wr_ptr + 1'd1;
			shown  <= rleft != 0;
			full_q <= wnext == FULL;
		end
	end
end

(* ramstyle = "no_rw_check" *) reg [WIDTH-1:0] ram [0:(1<<WIDTHU)-1];
reg [WIDTH-1:0] q_r = 0;
integer i;
initial for (i = 0; i < (1<<WIDTHU); i = i + 1) ram[i] = 0;

always @(posedge clock) begin
	if (vw) ram[wr_ptr] <= data;
	q_r <= ram[rd_next];
end

assign q     = q_r;
assign empty = ~shown;
assign full  = full_q;

endmodule

`default_nettype wire
