// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  video_packet_fifo.sv -- the 98.3 to 54 MHz pixel packet FIFO on the DE25-Nano, no megafunction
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

// rtl/ip/video_packet_fifo.sv's dcfifo (1024 x 30, show-ahead, both checks ON) for Agilex 5: q is the oldest word
// while rdempty is low. The Gray pointers cross in sys/lw_cdc.sv's lw_sync, whose names sys/lw_bridge.sdc bounds.

module video_packet_fifo
(
	input  wire        aclr,

	input  wire        wrclk,
	input  wire        wrreq,
	input  wire [29:0] data,
	output wire        wrfull,
	output wire  [9:0] wrusedw,

	input  wire        rdclk,
	input  wire        rdreq,
	output wire [29:0] q,
	output wire        rdempty,
	output wire  [9:0] rdusedw
);

localparam AW = 10;

function automatic [AW:0] gray(input [AW:0] b);
	gray = b ^ (b >> 1);
endfunction

function automatic [AW:0] bin(input [AW:0] g);
	reg [AW:0] b;
	integer i;
	b[AW] = g[AW];
	for (i = AW - 1; i >= 0; i = i - 1) b[i] = b[i+1] ^ g[i];
	bin = b;
endfunction

// aclr clears both sides at once; each leaves the clear on its own clock's second edge (dcfifo's *_aclr_synch ON).
// aclr must last longer than two clocks of each side: the bridge holds it for 8 rdclk or more.
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] wr_clr = 2'b11;
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] rd_clr = 2'b11;
always @(posedge wrclk or posedge aclr) if (aclr) wr_clr <= 2'b11; else wr_clr <= {wr_clr[0], 1'b0};
always @(posedge rdclk or posedge aclr) if (aclr) rd_clr <= 2'b11; else rd_clr <= {rd_clr[0], 1'b0};
wire wr_rst = wr_clr[1];
wire rd_rst = rd_clr[1];

(* preserve *) reg [AW:0] wptr_lwgray = 0;
(* preserve *) reg [AW:0] rptr_lwgray = 0;
wire [AW:0] wgray_r, rgray_w;
lw_sync #(.W(AW + 1), .GRAY(1)) w_sync(.clk(rdclk), .d(wptr_lwgray), .q(wgray_r));
lw_sync #(.W(AW + 1), .GRAY(1)) r_sync(.clk(wrclk), .d(rptr_lwgray), .q(rgray_w));

// ---- the write side; the level counts this clock's write at once and a read some clocks late, never too few words
reg    [AW:0] wptr = 0, rbin = 0;
reg           full = 0;
reg  [AW-1:0] wlevel = 0;
wire          we    = wrreq & ~full;
wire   [AW:0] wnext = wptr + {{AW{1'b0}}, we};
wire   [AW:0] wused = wnext - rbin;

always @(posedge wrclk or posedge wr_rst) begin
	if (wr_rst) begin
		wptr        <= 0;
		wptr_lwgray <= 0;
		rbin        <= 0;
		full        <= 0;
		wlevel      <= 0;
	end
	else begin
		wptr        <= wnext;
		wptr_lwgray <= gray(wnext);
		rbin        <= bin(rgray_w);
		full        <= wused[AW];
		wlevel      <= wused[AW-1:0];
	end
end

assign wrfull  = full;
assign wrusedw = wlevel;

// ---- the read side; empty falls on the edge that reads the head word, two rdclk or more after it was written
reg    [AW:0] rptr = 0;
reg           empty = 1;
reg  [AW-1:0] rlevel = 0;
wire          re    = rdreq & ~empty;
wire   [AW:0] rnext = rptr + {{AW{1'b0}}, re};
wire   [AW:0] wbin  = bin(wgray_r);
wire   [AW:0] rused = wbin - rnext;

always @(posedge rdclk or posedge rd_rst) begin
	if (rd_rst) begin
		rptr        <= 0;
		rptr_lwgray <= 0;
		empty       <= 1;
		rlevel      <= 0;
	end
	else begin
		rptr        <= rnext;
		rptr_lwgray <= gray(rnext);
		empty       <= rnext == wbin;
		rlevel      <= rused[AW-1:0];
	end
end

assign rdempty = empty;
assign rdusedw = rlevel;

a5_dpram_difclk #(.addr_width_a(AW), .data_width_a(30), .addr_width_b(AW), .data_width_b(30)) ram
(
	.clock0(wrclk), .address_a(wptr[AW-1:0]), .data_a(data), .enable_a(1'b1), .wren_a(we), .q_a(), .cs_a(1'b1),
	.clock1(rdclk), .address_b(rnext[AW-1:0]), .data_b(30'd0), .enable_b(1'b1), .wren_b(1'b0), .q_b(q), .cs_b(1'b1)
);

endmodule

`default_nettype wire
