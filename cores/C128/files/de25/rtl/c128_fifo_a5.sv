// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  c128_fifo_a5.sv -- the dcfifo of rtl/video_side_by_side.sv without a megafunction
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

// Two unrelated clocks, show-ahead, writes when full and reads when empty ignored. The text is opl3_fifo's of
// c64_opl_a5.sv with the sizes as parameters and wrfull. aclr is a level that lasts many clocks of both sides.
module c128_fifo #(parameter W = 80, parameter A = 8)
(
	input  wire         aclr,
	input  wire [W-1:0] data,
	input  wire         rdclk,
	input  wire         rdreq,
	input  wire         wrclk,
	input  wire         wrreq,
	output wire [W-1:0] q,
	output wire         rdempty,
	output wire         wrfull
);

function automatic [A:0] g2b(input [A:0] g);
	integer k;
	begin
		g2b[A] = g[A];
		for (k = A - 1; k >= 0; k = k - 1) g2b[k] = g2b[k+1] ^ g[k];
	end
endfunction

(* preserve *) reg rst_lwx = 1'b1;
always @(posedge wrclk) rst_lwx <= aclr;
wire rst_r;
lw_sync #(.W(1), .INIT(1'b1)) rst_sync(.clk(rdclk), .d(rst_lwx), .q(rst_r));

(* preserve *) reg [A:0] vfw_lwgray = '0, vfr_lwgray = '0;
wire [A:0] wg_r, rg_w;
lw_sync #(.W(A+1), .GRAY(1)) vfw_sync(.clk(rdclk), .d(vfw_lwgray), .q(wg_r));
lw_sync #(.W(A+1), .GRAY(1)) vfr_sync(.clk(wrclk), .d(vfr_lwgray), .q(rg_w));

// write side
reg  [A:0] wbin = '0;
wire [A:0] rbin_w = g2b(rg_w);
wire       full   = (wbin[A] != rbin_w[A]) && (wbin[A-1:0] == rbin_w[A-1:0]);
wire       we     = wrreq & ~full & ~rst_lwx;
wire [A:0] wbin_n = wbin + {{A{1'b0}}, we};
always @(posedge wrclk) begin
	wbin       <= rst_lwx ? '0 : wbin_n;
	vfw_lwgray <= rst_lwx ? '0 : wbin_n ^ (wbin_n >> 1);
end

// read side: the RAM is read at the next pointer, so q is the head word whenever rdempty is low
reg  [A:0] rbin   = '0;
reg        rempty = 1'b1;
wire [A:0] rbin_n = rbin + {{A{1'b0}}, rdreq & ~rempty};
always @(posedge rdclk) begin
	rbin       <= rst_r ? '0 : rbin_n;
	vfr_lwgray <= rst_r ? '0 : rbin_n ^ (rbin_n >> 1);
	rempty     <= rst_r | (rbin_n == g2b(wg_r));
end
assign rdempty = rempty;
assign wrfull  = full;

wire [W-1:0] qa_nc;
a5_dpram_difclk #(.addr_width_a(A), .data_width_a(W), .addr_width_b(A), .data_width_b(W)) ram (
	.clock0(wrclk), .address_a(wbin[A-1:0]), .data_a(data), .enable_a(1'b1), .wren_a(we), .q_a(qa_nc), .cs_a(1'b1),
	.clock1(rdclk), .address_b(rbin_n[A-1:0]), .data_b({W{1'b0}}), .enable_b(1'b1), .wren_b(1'b0), .q_b(q), .cs_b(1'b1));

endmodule

`default_nettype wire
