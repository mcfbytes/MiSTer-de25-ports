// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  snes_fifo_a5.sv -- a one-clock scfifo without a megafunction, from the SNES core (its de25/rtl/snes_mf_a5.sv)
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

// Show-ahead, module text unchanged from SNES, whose bench compared it with Intel's model (de25/NOTES.md, "Block RAM").

module snes_fifo_a5 #(parameter WIDTH = 8, WIDTHU = 5) (
	input  wire              clock,
	input  wire              aclr,
	input  wire              sclr,
	input  wire [WIDTH-1:0]  data,
	input  wire              wrreq,
	input  wire              rdreq,
	output wire [WIDTH-1:0]  q,
	output wire              empty,
	output wire              full,
	output wire [WIDTHU-1:0] usedw
);

localparam [WIDTHU-1:0] LAST = {WIDTHU{1'b1}};

reg               empty_dff = 1'b0, full_dff = 1'b0, rd_ptr_lsb = 1'b0;
reg               is_0_n = 1'b0, is_1 = 1'b0, is_2 = 1'b0;
reg  [WIDTHU-1:0] low_addressa = '0, wr_ptr = '0, used = '0;
reg  [WIDTHU-2:0] rd_ptr_msb = '0;

wire              vr = rdreq & empty_dff;
wire              vw = wrreq & ~full_dff;
wire              is_0 = ~is_0_n;
wire              same = ~(vw ^ vr);
wire              will_0 = sclr | (is_1 & vr & ~vw) | (is_0 & same);
wire              will_1 = ~sclr & ((is_1 & same) | (is_0 & vw & ~vr) | (is_2 & vr & ~vw));
wire              will_2 = ~sclr & ((is_2 & same) | (is_1 & vw & ~vr) | ((used == 3) & vr & ~vw));
wire              wait_state = will_1 & vw;
wire [WIDTHU-1:0] rd_ptr = {rd_ptr_msb, ~rd_ptr_lsb};
wire [WIDTHU-1:0] rd_addr = vr ? rd_ptr : low_addressa;

always @(posedge clock or posedge aclr) begin
	if (aclr) begin
		empty_dff    <= 1'b0;
		full_dff     <= 1'b0;
		rd_ptr_lsb   <= 1'b0;
		is_0_n       <= 1'b0;
		is_1         <= 1'b0;
		is_2         <= 1'b0;
		low_addressa <= '0;
		wr_ptr       <= '0;
		used         <= '0;
		rd_ptr_msb   <= '0;
	end
	else begin
		empty_dff    <= ~(will_0 | wait_state) & ~sclr;
		full_dff     <= ~sclr & ((vw & ~vr & (used == LAST)) | (full_dff & same));
		low_addressa <= sclr ? '0 : rd_addr;
		if (vr | sclr) rd_ptr_lsb <= ~rd_ptr_lsb & ~sclr;
		is_0_n       <= ~will_0;
		is_1         <= will_1;
		is_2         <= will_2;
		if (sclr) rd_ptr_msb <= '0; else if (vr & ~rd_ptr_lsb) rd_ptr_msb <= rd_ptr_msb + 1'd1;
		if (sclr) wr_ptr <= '0; else if (vw) wr_ptr <= wr_ptr + 1'd1;
		if (sclr) used <= '0; else if (vw ^ vr) used <= vw ? used + 1'd1 : used - 1'd1;
	end
end

// The netlist's RAM: write port at wr_ptr, read address registered, q unregistered (one clock from rd_addr).
reg [WIDTH-1:0] ram [0:(1<<WIDTHU)-1];
reg [WIDTH-1:0] q_r = '0;
integer         m;
initial for (m = 0; m < (1<<WIDTHU); m = m + 1) ram[m] = '0;
always @(posedge clock) begin
	if (vw) ram[wr_ptr] <= data;
	q_r <= ram[rd_addr];
end

assign q     = q_r;
assign empty = ~empty_dff;
assign full  = full_dff;
assign usedw = used;

endmodule

// rtl/c1530.sv's tap_fifo: an scfifo of 64 bytes WITHOUT show-ahead, so q takes the word on its read and holds it.
module tap_fifo (
	input  wire        aclr,
	input  wire        clock,
	input  wire  [7:0] data,
	input  wire        rdreq,
	input  wire        wrreq,
	output wire        empty,
	output wire        full,
	output reg   [7:0] q
);

wire [7:0] head;
snes_fifo_a5 #(.WIDTH(8), .WIDTHU(6)) fifo (.clock(clock), .aclr(aclr), .sclr(1'b0), .data(data), .wrreq(wrreq),
	.rdreq(rdreq), .q(head), .empty(empty), .full(full), .usedw());

always @(posedge clock or posedge aclr) begin
	if (aclr) q <= 8'd0;
	else if (rdreq & ~empty) q <= head;
end

endmodule

`default_nettype wire
