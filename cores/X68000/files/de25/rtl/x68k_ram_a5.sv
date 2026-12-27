// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  x68k_ram_a5.sv -- the X68000 core's RAMs on Agilex 5 (de25/NOTES.md, "Block RAM")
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

// CONTRACT. The RAM cores behind x68k_ram_a5.vhd, which has the entities of the core's altsyncram files. clk_f is the
// 80 MHz clock and clk_h the 40 MHz clock of one PLL, rising together; Agilex 5 has no two-clock true dual port.

// ph is high in the second half of a clk_h period: the clk_f edge that ends it is clk_h's own rising edge.
module x68k_half_phase (
	input  wire clk_f,
	input  wire clk_h,
	output wire ph
);

// Not under the 40 to 80 MHz multicycle: X68000_DE25.sdc times x68k_ph_tg to clk_f at one clk_f period.
(* preserve *) reg x68k_ph_tg = 1'b0;
(* preserve *) reg x68k_ph_q  = 1'b0;
(* preserve *) reg x68k_ph    = 1'b0;

always @(posedge clk_h) x68k_ph_tg <= ~x68k_ph_tg;
always @(posedge clk_f) begin
	x68k_ph_q <= x68k_ph_tg;
	x68k_ph   <= x68k_ph_tg ^ x68k_ph_q;
end
assign ph = x68k_ph;

endmodule


// True dual port on clk_f. Port f is a clk_f port. Port h has a clk_h port's timing: its address and write are taken
// at clk_h's edge only; at the edge between, the same address is read again. If port f writes that word at that edge,
// q_h is undefined until clk_h's next edge. The SDC names half_ram and the half_* registers.
module x68k_tdp_half #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clk_f,
	input  wire [AW-1:0] addr_f,
	input  wire [DW-1:0] d_f,
	input  wire          we_f,
	output wire [DW-1:0] q_f,
	input  wire          clk_h,
	input  wire [AW-1:0] addr_h,
	input  wire [DW-1:0] d_h,
	input  wire          we_h,
	output wire [DW-1:0] q_h
);

wire          ph;
reg  [AW-1:0] half_a = {AW{1'b0}};

x68k_half_phase phase (.clk_f(clk_f), .clk_h(clk_h), .ph(ph));
always @(posedge clk_f) if (ph) half_a <= addr_h;

a5_tdp #(.ABITS(AW), .BYTES(1), .BSIZE(DW)) half_ram (
	.clock(clk_f),
	.address_a(addr_f), .data_a(d_f), .wren_a(we_f), .byteena_a(1'b1), .q_a(q_f),
	.address_b(ph ? addr_h : half_a), .data_b(d_h), .wren_b(we_h & ph), .byteena_b(1'b1), .q_b(q_h)
);

endmodule


// One byte lane of a graphics RAM bank: port h reads and writes with one enable per nibble, port f reads. A write of
// one nibble reads the byte at clk_h's edge and writes it back, merged, at the clk_f edge after it.
module x68k_gvram_lane #(
	parameter AW = 16
) (
	input  wire          clk_f,
	input  wire [AW-1:0] addr_f,
	output wire [7:0]    q_f,
	input  wire          clk_h,
	input  wire [AW-1:0] addr_h,
	input  wire [7:0]    d_h,
	input  wire          we_h,
	input  wire [1:0]    ne_h,
	output wire [7:0]    q_h
);

wire          ph;
reg  [AW-1:0] half_a = {AW{1'b0}};
reg  [7:0]    half_d = 8'd0;
reg  [1:0]    half_n = 2'd0;
reg           half_p = 1'b0;

x68k_half_phase phase (.clk_f(clk_f), .clk_h(clk_h), .ph(ph));
always @(posedge clk_f) if (ph) begin
	half_a <= addr_h;
	half_d <= d_h;
	half_n <= ne_h;
	half_p <= we_h & (ne_h[1] ^ ne_h[0]);
end

wire [7:0] merged = {half_n[1] ? half_d[7:4] : q_h[7:4], half_n[0] ? half_d[3:0] : q_h[3:0]};

a5_tdp #(.ABITS(AW), .BYTES(1), .BSIZE(8)) half_ram (
	.clock(clk_f),
	.address_a(addr_f), .data_a(8'd0), .wren_a(1'b0), .byteena_a(1'b1), .q_a(q_f),
	.address_b(ph ? addr_h : half_a), .data_b(ph ? d_h : merged),
	.wren_b(ph ? (we_h & (&ne_h)) : half_p), .byteena_b(1'b1), .q_b(q_h)
);

endmodule


// Simple dual port with byte enables: written on wclk, read on rclk (may be one clock).
module x68k_sdp_be #(
	parameter AW    = 7,
	parameter BYTES = 2
) (
	input  wire               wclk,
	input  wire [BYTES-1:0]   we,
	input  wire [AW-1:0]      waddr,
	input  wire [BYTES*8-1:0] wdata,
	input  wire               rclk,
	input  wire [AW-1:0]      raddr,
	output reg  [BYTES*8-1:0] q
);

(* ramstyle = "M20K, no_rw_check" *) reg [BYTES-1:0][7:0] be_mem [0:2**AW-1];
integer i;

initial begin
	for (i = 0; i < 2**AW; i = i + 1) be_mem[i] = 0;
	q = 0;
end

always @(posedge wclk) for (i = 0; i < BYTES; i = i + 1) if (we[i]) be_mem[waddr][i] <= wdata[i*8 +: 8];
always @(posedge rclk) q <= be_mem[raddr];

endmodule


// Simple dual port on one clock; a read of the word being written gives the old data.
module x68k_sdp_old #(
	parameter AW = 9,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] waddr,
	input  wire [DW-1:0] wdata,
	input  wire [AW-1:0] raddr,
	output reg  [DW-1:0] q
);

(* ramstyle = "M20K" *) reg [DW-1:0] old_mem [0:2**AW-1];
integer i;

initial begin
	for (i = 0; i < 2**AW; i = i + 1) old_mem[i] = 0;
	q = 0;
end

always @(posedge clk) begin
	if (we) old_mem[waddr] <= wdata;
	q <= old_mem[raddr];
end

endmodule


// Simple dual port in MLAB: written on wclk, read into a register on rclk.
module x68k_sdp_mlab #(
	parameter AW = 6,
	parameter DW = 16
) (
	input  wire          wclk,
	input  wire          we,
	input  wire [AW-1:0] waddr,
	input  wire [DW-1:0] wdata,
	input  wire          rclk,
	input  wire [AW-1:0] raddr,
	output reg  [DW-1:0] q
);

(* ramstyle = "MLAB, no_rw_check" *) reg [DW-1:0] lab_mem [0:2**AW-1];
integer i;

initial begin
	for (i = 0; i < 2**AW; i = i + 1) lab_mem[i] = 0;
	q = 0;
end

always @(posedge wclk) if (we) lab_mem[waddr] <= wdata;
always @(posedge rclk) q <= lab_mem[raddr];

endmodule


// One byte lane of the battery-backed RAM, true dual port on one clock. LANE 1 is the high byte of its default words.
// The words are rtl/diskemu/sramdefault.hex's; tb/de25/x68k_vhdl.py --check compares them with that file.
module x68k_sram_lane #(
	parameter LANE = 0
) (
	input  wire        clock,
	input  wire [12:0] address_a,
	input  wire [7:0]  data_a,
	input  wire        wren_a,
	output reg  [7:0]  q_a,
	input  wire [12:0] address_b,
	input  wire [7:0]  data_b,
	input  wire        wren_b,
	output reg  [7:0]  q_b
);

function automatic [15:0] sram_default(input [12:0] a);
	case (a)
		13'h0000: sram_default = 16'h7782;
		13'h0001: sram_default = 16'h3836;
		13'h0002: sram_default = 16'h3030;
		13'h0003: sram_default = 16'h5730;
		13'h0004: sram_default = 16'h7000;
		13'h0006: sram_default = 16'hfe00;
		13'h0007: sram_default = 16'hfc4f;
		13'h0008: sram_default = 16'hed00;
		13'h0009: sram_default = 16'h0001;
		13'h000a: sram_default = 16'hffff;
		13'h000b: sram_default = 16'hffff;
		13'h000d: sram_default = 16'h076e;
		13'h000e: sram_default = 16'h1000;
		13'h0011: sram_default = 16'hffff;
		13'h0013: sram_default = 16'h0007;
		13'h0014: sram_default = 16'h000e;
		13'h0015: sram_default = 16'h000d;
		13'h0018: sram_default = 16'h3ef8;
		13'h0019: sram_default = 16'hc0ff;
		13'h001a: sram_default = 16'hfeff;
		13'h001b: sram_default = 16'ha8cd;
		13'h001c: sram_default = 16'h2240;
		13'h001d: sram_default = 16'h0203;
		13'h001e: sram_default = 16'h0800;
		13'h0021: sram_default = 16'h1200;
		13'h0023: sram_default = 16'h0d00;
		13'h0024: sram_default = 16'hff00;
		13'h0025: sram_default = 16'h00dc;
		13'h0026: sram_default = 16'h0004;
		13'h0027: sram_default = 16'h0101;
		13'h0029: sram_default = 16'h2000;
		13'h002a: sram_default = 16'h0900;
		13'h002b: sram_default = 16'h01f9;
		13'h002d: sram_default = 16'h0001;
		13'h0037: sram_default = 16'h5600;
		13'h0039: sram_default = 16'h5800;
		13'h003a: sram_default = 16'h0600;
		13'h003b: sram_default = 16'h0200;
		13'h003c: sram_default = 16'h2000;
		13'h0040: sram_default = 16'h000f;
		13'h0041: sram_default = 16'h0053;
		13'h0042: sram_default = 16'h0006;
		13'h0043: sram_default = 16'h0060;
		13'h0044: sram_default = 16'h00fe;
		13'h0046: sram_default = 16'h0023;
		default: sram_default = 16'h0000;
	endcase
endfunction

(* ramstyle = "M20K, no_rw_check" *) reg [7:0] sram_mem [0:8191];
integer i;
reg [15:0] w;

initial begin
	for (i = 0; i < 8192; i = i + 1) begin
		w = sram_default(i[12:0]);
		sram_mem[i] = LANE ? w[15:8] : w[7:0];
	end
end

always @(posedge clock) begin
	if (wren_a) begin
		sram_mem[address_a] <= data_a;
		q_a <= data_a;
	end
	else q_a <= sram_mem[address_a];
end

always @(posedge clock) begin
	if (wren_b) begin
		sram_mem[address_b] <= data_b;
		q_b <= data_b;
	end
	else q_b <= sram_mem[address_b];
end

endmodule

`default_nettype wire
