// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  c64_opl_a5.sv -- the OPL sequencer's RAM, FIFO and clock crossings on the DE25-Nano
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

// rtl/opl3/opl3fm.sv's opl3_mem and opl3_fifo, and the crossings between clk_sys and clk48. On the DE10 the two come from
// one PLL; here clk48 stays at one rate and is asynchronous to clk_sys (de25/NOTES.md, "Clocks").

// A one-clock true dual-port RAM with contents, one byte wide: a5_tdp's form (ram_a5.sv) with $readmemh
module c64_tdp_init #(parameter ABITS = 12, parameter FILE = "")
(
	input  wire             clock,
	input  wire [ABITS-1:0] address_a,
	input  wire       [7:0] data_a,
	input  wire             wren_a,
	output reg        [7:0] q_a,
	input  wire [ABITS-1:0] address_b,
	input  wire       [7:0] data_b,
	input  wire             wren_b,
	output reg        [7:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [7:0] mem [0:(1<<ABITS)-1];
initial $readmemh(FILE, mem);

always @(posedge clock) begin
	if (wren_a) begin
		mem[address_a] <= data_a;
		q_a <= data_a;
	end
	else q_a <= mem[address_a];
end

always @(posedge clock) begin
	if (wren_b) begin
		mem[address_b] <= data_b;
		q_b <= data_b;
	end
	else q_b <= mem[address_b];
end

endmodule


// 8 KB: bytes for the Z80, words for the sequencer. One RAM per byte lane; opl3prg.mem is split by tb/de25/c64_opl_mem.py
module opl3_mem
(
	input  wire        clk,
	input  wire        we1,
	input  wire [12:0] addr1,
	input  wire  [7:0] data_in1,
	output wire  [7:0] data_out1,

	input  wire        we2,
	input  wire [11:0] addr2,
	input  wire [15:0] data_in2,
	output wire [15:0] data_out2
);

wire [7:0] q_lo, q_hi;
reg        lane;
always @(posedge clk) lane <= addr1[0];
assign data_out1 = lane ? q_hi : q_lo;

c64_tdp_init #(.ABITS(12), .FILE("de25/rtl/opl3prg_lo.mem")) lo (.clock(clk),
	.address_a(addr1[12:1]), .data_a(data_in1), .wren_a(we1 & ~addr1[0]), .q_a(q_lo),
	.address_b(addr2), .data_b(data_in2[7:0]), .wren_b(we2), .q_b(data_out2[7:0]));
c64_tdp_init #(.ABITS(12), .FILE("de25/rtl/opl3prg_hi.mem")) hi (.clock(clk),
	.address_a(addr1[12:1]), .data_a(data_in1), .wren_a(we1 & addr1[0]), .q_a(q_hi),
	.address_b(addr2), .data_b(data_in2[15:8]), .wren_b(we2), .q_b(data_out2[15:8]));

endmodule


// The dcfifo of opl3fm.sv: 1024 x 10, show-ahead, writes when full and reads when empty ignored. Gray pointers through
// sys/lw_cdc.sv's lw_sync; aclr is a wrclk level that lasts many clocks of both sides (the core's reset).
module opl3_fifo
(
	input  wire       aclr,
	input  wire [9:0] data,
	input  wire       rdclk,
	input  wire       rdreq,
	input  wire       wrclk,
	input  wire       wrreq,
	output wire [9:0] q,
	output wire       rdempty
);

localparam A = 10;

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

(* preserve *) reg [A:0] ofw_lwgray = '0, ofr_lwgray = '0;
wire [A:0] wg_r, rg_w;
lw_sync #(.W(A+1), .GRAY(1)) ofw_sync(.clk(rdclk), .d(ofw_lwgray), .q(wg_r));
lw_sync #(.W(A+1), .GRAY(1)) ofr_sync(.clk(wrclk), .d(ofr_lwgray), .q(rg_w));

// write side
reg  [A:0] wbin = '0;
wire [A:0] rbin_w = g2b(rg_w);
wire       full   = (wbin[A] != rbin_w[A]) && (wbin[A-1:0] == rbin_w[A-1:0]);
wire       we     = wrreq & ~full & ~rst_lwx;
wire [A:0] wbin_n = wbin + {{A{1'b0}}, we};
always @(posedge wrclk) begin
	wbin       <= rst_lwx ? '0 : wbin_n;
	ofw_lwgray <= rst_lwx ? '0 : wbin_n ^ (wbin_n >> 1);
end

// read side: the RAM is read at the next pointer, so q is the head word whenever rdempty is low
reg  [A:0] rbin   = '0;
reg        rempty = 1'b1;
wire [A:0] rbin_n = rbin + {{A{1'b0}}, rdreq & ~rempty};
always @(posedge rdclk) begin
	rbin       <= rst_r ? '0 : rbin_n;
	ofr_lwgray <= rst_r ? '0 : rbin_n ^ (rbin_n >> 1);
	rempty     <= rst_r | (rbin_n == g2b(wg_r));
end
assign rdempty = rempty;

wire [9:0] qa_nc;
a5_dpram_difclk #(.addr_width_a(A), .data_width_a(10), .addr_width_b(A), .data_width_b(10)) ram (
	.clock0(wrclk), .address_a(wbin[A-1:0]), .data_a(data), .enable_a(1'b1), .wren_a(we), .q_a(qa_nc), .cs_a(1'b1),
	.clock1(rdclk), .address_b(rbin_n[A-1:0]), .data_b(10'd0), .enable_b(1'b1), .wren_b(1'b0), .q_b(q), .cs_b(1'b1));

endmodule


// clk_sys levels into clk48: the reset, and the samples back out as whole words
module c64_opl_rst
(
	input  wire clk_s,
	input  wire rst_s,       // a clk_s level
	input  wire clk_d,
	output wire rst_d
);

(* preserve *) reg rst_lwx = 1'b1;
always @(posedge clk_s) rst_lwx <= rst_s;
lw_sync #(.W(1), .INIT(1'b1)) sync(.clk(clk_d), .d(rst_lwx), .q(rst_d));

endmodule

module c64_opl_out
(
	input  wire        clk_s,     // clk48
	input  wire [31:0] d,
	input  wire        clk_d,     // clk_sys
	output wire [31:0] q
);

// a new word is taken whenever the last one has been answered: many times in a 44.1 kHz sample
wire busy_nc, v_nc;
lw_xfer #(.W(32)) x(.s_clk(clk_s), .s_go(1'b1), .s_d(d), .s_busy(busy_nc), .d_clk(clk_d), .d_q(q), .d_v(v_nc));

endmodule

`default_nettype wire
