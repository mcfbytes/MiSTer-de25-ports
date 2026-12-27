// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  cdi_ram_a5.sv -- the CD-i core's block RAMs on the DE25-Nano (Agilex 5)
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


// The core's RAM modules under their own names and ports, in forms Quartus Prime Pro builds in M20K (de25/NOTES.md,
// "Block RAM"). de25/files_de25.qip lists this file in place of the upstream ones; CDi_DE25 only.
`include "videotypes.svh"

// Two read/write ports on one clock. A port reads its own new data and the other port's OLD data, which M20K does not
// do by itself: writes land one clock late and are forwarded meanwhile. Two writes to one word: port B's lands.
module cdi_a5_tdp #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire [AW-1:0] addr_a,
	input  wire [DW-1:0] d_a,
	input  wire          we_a,
	output wire [DW-1:0] q_a,
	input  wire [AW-1:0] addr_b,
	input  wire [DW-1:0] d_b,
	input  wire          we_b,
	output wire [DW-1:0] q_b
);

(* ramstyle = "no_rw_check" *) bit [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] qa_raw = '0, qb_raw = '0, fa = '0, fb = '0;
reg          sa = 1'b0, sb = 1'b0;
reg [AW-1:0] pa_addr = '0, pb_addr = '0;
reg [DW-1:0] pa_d = '0, pb_d = '0;
reg          pa_we = 1'b0, pb_we = 1'b0;
wire         pa_lands = pa_we && !(pb_we && pb_addr == pa_addr);

assign q_a = sa ? fa : qa_raw;
assign q_b = sb ? fb : qb_raw;

always @(posedge clk) begin
	pa_we <= we_a; pa_addr <= addr_a; pa_d <= d_a;
	pb_we <= we_b; pb_addr <= addr_b; pb_d <= d_b;
end

always @(posedge clk) begin
	if (pa_lands) mem[pa_addr] <= pa_d;
	qa_raw <= mem[addr_a];
	sa <= 1'b1;
	if (we_a)                            fa <= d_a;
	else if (pb_we && pb_addr == addr_a) fa <= pb_d;
	else if (pa_we && pa_addr == addr_a) fa <= pa_d;
	else                                 sa <= 1'b0;
end

always @(posedge clk) begin
	if (pb_we) mem[pb_addr] <= pb_d;
	qb_raw <= mem[addr_b];
	sb <= 1'b1;
	if (we_b)                            fb <= d_b;
	else if (pb_we && pb_addr == addr_b) fb <= pb_d;
	else if (pa_we && pa_addr == addr_b) fb <= pa_d;
	else                                 sb <= 1'b0;
end

endmodule


// One write port and one read port on one clock; a read of the word written in that clock gives the OLD data.
module cdi_a5_sdp_old #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] waddr,
	input  wire [DW-1:0] d,
	input  wire [AW-1:0] raddr,
	output wire [DW-1:0] q
);

(* ramstyle = "no_rw_check" *) bit [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] q_raw = '0, f = '0, p_d = '0;
reg [AW-1:0] p_addr = '0;
reg          p_we = 1'b0, s = 1'b0;

assign q = s ? f : q_raw;

always @(posedge clk) begin
	p_we <= we; p_addr <= waddr; p_d <= d;
	if (p_we) mem[p_addr] <= p_d;
	q_raw <= mem[raddr];
	s <= p_we && p_addr == raddr;
	f <= p_d;
end

endmodule


// One write port and one read port, each on its own clock. A read of the word being written is undefined, as on the DE10.
module cdi_a5_sdp_2clk #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clkw,
	input  wire          we,
	input  wire [AW-1:0] waddr,
	input  wire [DW-1:0] d,
	input  wire          clkr,
	input  wire [AW-1:0] raddr,
	output reg  [DW-1:0] q
);

(* ramstyle = "no_rw_check" *) bit [DW-1:0] mem2 [0:2**AW-1];

always @(posedge clkw) if (we) mem2[waddr] <= d;
always @(posedge clkr) q <= mem2[raddr];

endmodule


// A soft CPU's program and data memory: port 1 reads and writes bytes, port 2 only fetches (every instance ties we2 to
// 0), so it is two copies. A read of the word written in that clock is undefined: only a store's unused answer is one.
module cdi_a5_firmware #(
	parameter AW    = 8,
	parameter DEPTH = 256,
	parameter INIT  = ""
) (
	input  wire          clk,
	input  wire [AW-1:0] addr1,
	input  wire          we1,
	input  wire    [3:0] be1,
	input  wire   [31:0] d1,
	output reg    [31:0] q1,
	input  wire [AW-1:0] addr2,
	output reg    [31:0] q2
);

(* ramstyle = "no_rw_check" *) logic [3:0][7:0] ram1 [0:DEPTH-1];
(* ramstyle = "no_rw_check" *) logic [3:0][7:0] ram2 [0:DEPTH-1];

initial begin
	$readmemh(INIT, ram1);
	$readmemh(INIT, ram2);
end

always @(posedge clk) begin
	if (we1) begin
		if (be1[0]) ram1[addr1][0] <= d1[7:0];
		if (be1[1]) ram1[addr1][1] <= d1[15:8];
		if (be1[2]) ram1[addr1][2] <= d1[23:16];
		if (be1[3]) ram1[addr1][3] <= d1[31:24];
	end
	q1 <= ram1[addr1];
end

always @(posedge clk) begin
	if (we1) begin
		if (be1[0]) ram2[addr1][0] <= d1[7:0];
		if (be1[1]) ram2[addr1][1] <= d1[15:8];
		if (be1[2]) ram2[addr1][2] <= d1[23:16];
		if (be1[3]) ram2[addr1][3] <= d1[31:24];
	end
	q2 <= ram2[addr2];
end

endmodule


module audio_firmware_memory #(
	parameter ADDRESS_WIDTH = 13
) (
	input  wire [ADDRESS_WIDTH-1:0] addr1,
	input  wire [ADDRESS_WIDTH-1:0] addr2,
	input  wire               [3:0] be1,
	input  wire               [3:0] be2,
	input  wire              [31:0] data_in1,
	input  wire              [31:0] data_in2,
	input  wire                     we1,
	input  wire                     we2,
	input  wire                     clk,
	output wire              [31:0] data_out1,
	output wire              [31:0] data_out2
);

cdi_a5_firmware #(.AW(ADDRESS_WIDTH), .DEPTH(17000 >> 2), .INIT("rtl/vmpeg/fma/firmware.mem")) ram (
	.clk(clk), .addr1(addr1), .we1(we1), .be1(be1), .d1(data_in1), .q1(data_out1), .addr2(addr2), .q2(data_out2)
);

endmodule


module decoder_firmware_memory #(
	parameter ADDRESS_WIDTH = 12
) (
	input  wire [ADDRESS_WIDTH-1:0] addr1,
	input  wire [ADDRESS_WIDTH-1:0] addr2,
	input  wire               [3:0] be1,
	input  wire               [3:0] be2,
	input  wire              [31:0] data_in1,
	input  wire              [31:0] data_in2,
	input  wire                     we1,
	input  wire                     we2,
	input  wire                     clk,
	output wire              [31:0] data_out1,
	output wire              [31:0] data_out2
);

cdi_a5_firmware #(.AW(ADDRESS_WIDTH), .DEPTH(11000 >> 2), .INIT("rtl/vmpeg/fmv/firmware.mem")) ram (
	.clk(clk), .addr1(addr1), .we1(we1), .be1(be1), .d1(data_in1), .q1(data_out1), .addr2(addr2), .q2(data_out2)
);

endmodule


module worker_firmware_memory #(
	parameter ADDRESS_WIDTH = 10
) (
	input  wire [ADDRESS_WIDTH-1:0] addr1,
	input  wire [ADDRESS_WIDTH-1:0] addr2,
	input  wire               [3:0] be1,
	input  wire               [3:0] be2,
	input  wire              [31:0] data_in1,
	input  wire              [31:0] data_in2,
	input  wire                     we1,
	input  wire                     we2,
	input  wire                     clk,
	output wire              [31:0] data_out1,
	output wire              [31:0] data_out2
);

cdi_a5_firmware #(.AW(ADDRESS_WIDTH), .DEPTH(2900 >> 2), .INIT("rtl/vmpeg/fmv/firmware2.mem")) ram (
	.clk(clk), .addr1(addr1), .we1(we1), .be1(be1), .d1(data_in1), .q1(data_out1), .addr2(addr2), .q2(data_out2)
);

endmodule


// Decoder CPU <-> worker CPU memory: four byte-wide RAMs in place of altsyncram's byte enables
module dualport_shared_ram #(
	parameter ADDRESS_WIDTH = 11
) (
	input  wire [ADDRESS_WIDTH-1:0] addr1,
	input  wire [ADDRESS_WIDTH-1:0] addr2,
	input  wire               [3:0] be1,
	input  wire               [3:0] be2,
	input  wire              [31:0] data_in1,
	input  wire              [31:0] data_in2,
	input  wire                     we1,
	input  wire                     we2,
	input  wire                     clk,
	output wire              [31:0] data_out1,
	output wire              [31:0] data_out2
);

genvar i;
generate
	for (i = 0; i < 4; i = i + 1) begin : lane
		cdi_a5_tdp #(.AW(ADDRESS_WIDTH), .DW(8)) ram (
			.clk(clk),
			.addr_a(addr1), .d_a(data_in1[8*i +: 8]), .we_a(we1 & be1[i]), .q_a(data_out1[8*i +: 8]),
			.addr_b(addr2), .d_b(data_in2[8*i +: 8]), .we_b(we2 & be2[i]), .q_b(data_out2[8*i +: 8])
		);
	end
endgenerate

endmodule


// The video stream FIFO: bytes in on one clock, words out on another. One RAM a byte lane, so a byte being written
// cannot disturb the finished bytes of its word.
module mpeg_input_stream_fifo_64k (
	input  wire [15:0] waddr,
	input  wire  [7:0] wdata,
	input  wire        we,
	input  wire        clkw,
	input  wire        clkr,
	input  wire [13:0] raddr,
	output wire [31:0] q
);

genvar i;
generate
	for (i = 0; i < 4; i = i + 1) begin : lane
		cdi_a5_sdp_2clk #(.AW(14), .DW(8)) ram (
			.clkw(clkw), .we(we && waddr[1:0] == i), .waddr(waddr[15:2]), .d(wdata),
			.clkr(clkr), .raddr(raddr), .q(q[8*i +: 8])
		);
	end
endgenerate

endmodule


// The audio stream FIFO, on one clock
module mpeg_input_stream_fifo_8k (
	input  wire [12:0] waddr,
	input  wire  [7:0] wdata,
	input  wire        we,
	input  wire        clk,
	input  wire [10:0] raddr,
	output wire [31:0] q
);

genvar i;
generate
	for (i = 0; i < 4; i = i + 1) begin : lane
		cdi_a5_sdp_old #(.AW(11), .DW(8)) ram (
			.clk(clk), .we(we && waddr[1:0] == i), .waddr(waddr[12:2]), .d(wdata), .raddr(raddr), .q(q[8*i +: 8])
		);
	end
endgenerate

endmodule


// A display line: 64-bit words in on clk_in, bytes out on clk_out one clock after raddr. The byte is selected behind
// the RAM's read (upstream's mixed-width RAM selects it inside).
module cdi_a5_line_buffer #(
	parameter AW = 7                // words of 8 bytes
) (
	input  wire          clk_in,
	input  wire          reset,
	input  wire   [63:0] wdata,
	input  wire          we,
	input  wire          clk_out,
	input  wire [AW+2:0] raddr,
	output wire    [7:0] q
);

reg [AW-1:0] waddr = '0;
always @(posedge clk_in) begin
	if (reset) waddr <= '0;
	if (we) waddr <= waddr + 1'd1;
end

wire [63:0] word;
cdi_a5_sdp_2clk #(.AW(AW), .DW(64)) ram (
	.clkw(clk_in), .we(we), .waddr(waddr), .d(wdata), .clkr(clk_out), .raddr(raddr[AW+2:3]), .q(word)
);

reg [2:0] sel = 3'd0;
always @(posedge clk_out) sel <= raddr[2:0];
assign q = word[{sel, 3'b000} +: 8];

endmodule


module ddr_luma_line_buffer (
	input  wire        clk_in,
	input  wire        reset,
	input  wire [63:0] wdata,
	input  wire        we,
	input  wire        clk_out,
	input  wire  [9:0] raddr,
	output wire  [7:0] q
);

cdi_a5_line_buffer #(.AW(7)) ram (
	.clk_in(clk_in), .reset(reset), .wdata(wdata), .we(we), .clk_out(clk_out), .raddr(raddr), .q(q)
);

endmodule


module ddr_chroma_line_buffer (
	input  wire        clk_in,
	input  wire        reset,
	input  wire [63:0] wdata,
	input  wire        we,
	input  wire        clk_out,
	input  wire  [8:0] raddr,
	output wire  [7:0] q
);

cdi_a5_line_buffer #(.AW(6)) ram (
	.clk_in(clk_in), .reset(reset), .wdata(wdata), .we(we), .clk_out(clk_out), .raddr(raddr), .q(q)
);

endmodule


// The three RAMs below have their upstream text inside larger files, under `ifndef MISTER_DE25 there
module nvram_dual_port_memory (
	input  wire        clk,
	input  wire  [7:0] data_a,
	input  wire  [7:0] data_b,
	input  wire [12:0] addr_a,
	input  wire [12:0] addr_b,
	input  wire        we_a,
	input  wire        we_b,
	output wire  [7:0] q_a,
	output wire  [7:0] q_b
);

cdi_a5_tdp #(.AW(13), .DW(8)) ram (
	.clk(clk), .addr_a(addr_a), .d_a(data_a), .we_a(we_a), .q_a(q_a),
	.addr_b(addr_b), .d_b(data_b), .we_b(we_b), .q_b(q_b)
);

endmodule


module cdic_dual_port_memory (
	input  wire        clk,
	input  wire [15:0] data_a,
	input  wire [15:0] data_b,
	input  wire [12:0] addr_a,
	input  wire [12:0] addr_b,
	input  wire        we_a,
	input  wire        we_b,
	output wire [15:0] q_a,
	output wire [15:0] q_b
);

cdi_a5_tdp #(.AW(13), .DW(16)) ram (
	.clk(clk), .addr_a(addr_a), .d_a(data_a), .we_a(we_a), .q_a(q_a),
	.addr_b(addr_b), .d_b(data_b), .we_b(we_b), .q_b(q_b)
);

endmodule


module clut_dual_port_memory (
	input  wire      clk,
	input  rgb888_s  data_a,
	input  rgb888_s  data_b,
	input  wire [7:0] addr_a,
	input  wire [7:0] addr_b,
	input  wire      we_a,
	input  wire      we_b,
	output rgb888_s  q_a,
	output rgb888_s  q_b
);

wire [23:0] qa, qb;
assign q_a = qa;
assign q_b = qb;

cdi_a5_tdp #(.AW(8), .DW(24)) ram (
	.clk(clk), .addr_a(addr_a), .d_a(data_a), .we_a(we_a), .q_a(qa),
	.addr_b(addr_b), .d_b(data_b), .we_b(we_b), .q_b(qb)
);

endmodule
