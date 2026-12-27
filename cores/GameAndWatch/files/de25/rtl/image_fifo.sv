// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  image_fifo.sv -- the scan-line FIFOs of the picture reader on the DE25-Nano, no megafunction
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

// rtl/ip/image_fifo.v's dcfifo_mixed_widths (1024 x 24, normal mode, both checks ON) as the core uses it: wrclk and
// rdclk are one net (gameandwatch.sv's clk_sys), so one clock, and a word can be read on the edge after its write.

module image_fifo
(
	input  wire        aclr,
	input  wire [23:0] data,
	input  wire        rdclk,
	input  wire        rdreq,
	input  wire        wrclk,
	input  wire        wrreq,
	output wire [23:0] q,
	output wire        rdempty,
	output wire  [9:0] rdusedw,
	output wire        wrfull,
	output wire  [9:0] wrusedw
);

localparam AW = 10;

// aclr comes from wrclk registers in rgb_controller.sv; taken on the next edge, which ignores a write and a read as
// dcfifo does while aclr is high.
reg  [AW:0] wptr = 0, rptr = 0;
reg         zero = 1;        // q reads 0 from a clear to the first read, as dcfifo's cleared output (de25/NOTES.md)
reg  [23:0] ram_q;

wire [AW:0] used = wptr - rptr;
wire        we   = wrreq & ~used[AW] & ~aclr;
wire        re   = rdreq & (used != 0) & ~aclr;

always @(posedge wrclk) begin
	if (aclr) begin
		wptr <= 0;
		rptr <= 0;
		zero <= 1;
	end
	else begin
		if (we) wptr <= wptr + 1'd1;
		if (re) begin
			rptr <= rptr + 1'd1;
			zero <= 0;
		end
	end
end

(* ramstyle = "M20K, no_rw_check" *) reg [23:0] mem [0:(1<<AW)-1];
always @(posedge wrclk) if (we) mem[wptr[AW-1:0]] <= data;
always @(posedge wrclk) if (re) ram_q <= mem[rptr[AW-1:0]];

assign q       = zero ? 24'd0 : ram_q;
assign rdempty = used == 0;
assign wrfull  = used[AW];
assign rdusedw = used[AW-1:0];
assign wrusedw = used[AW-1:0];

wire unused = rdclk;         // the same net as wrclk

endmodule

`default_nettype wire
