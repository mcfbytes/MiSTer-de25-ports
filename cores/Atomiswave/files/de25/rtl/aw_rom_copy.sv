// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  aw_rom_copy.sv -- the game image from the HPS's DDR to the fabric's, before the machine starts (DE25-Nano)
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

// Main writes the image into the HPS DDR (DDRAM); the machine reads DDRAM2. From `start` to `busy` low, words
// [FIRST, LAST) go over in bursts of 64; between them the machine's arbiter (a_*) keeps the port (de25/NOTES.md, "Memory").
module aw_rom_copy #(
	parameter [25:0] FIRST = 26'h080_0000,      // 64-bit words of the core's window, multiples of 64
	parameter [25:0] LAST  = 26'h302_0000,
	parameter [28:0] BASE  = 29'h400_0000
) (
	input  wire        clk,
	input  wire        rst,
	input  wire        start,       // a pulse: the image is complete
	input  wire        stop,        // another download began: give up at the next burst
	output wire        busy,
	// DDRAM, read only
	input  wire        s_busy,
	output reg         s_rd,
	output wire [28:0] s_addr,
	output wire [7:0]  s_burst,
	input  wire [63:0] s_dout,
	input  wire        s_dready,
	// the machine's arbiter
	input  wire        a_rd,
	input  wire        a_we,
	input  wire [28:0] a_addr,
	input  wire [7:0]  a_burst,
	input  wire [63:0] a_din,
	input  wire [7:0]  a_be,
	output wire        a_busy,
	// DDRAM2
	input  wire        d_busy,
	output wire        d_rd,
	output wire        d_we,
	output wire [28:0] d_addr,
	output wire [7:0]  d_burst,
	output wire [63:0] d_din,
	output wire [7:0]  d_be
);
localparam [19:0] N0 = FIRST[25:6], N1 = LAST[25:6];

reg         pend = 1'b0, run = 1'b0;
reg  [19:0] rb = 20'd0, wb = 20'd0;     // the next burst to read, to write
reg  [6:0]  rn = 7'd0;                  // words come in: which half and where
reg  [1:0]  asked = 2'd0, full = 2'd0;  // bursts asked for and not written yet; bursts in the buffer
reg         own = 1'b0;                 // the port is the copy's
reg  [6:0]  wn = 7'd0;                  // the word on the port
reg  [7:0]  a_left = 8'd0;              // words the arbiter's write burst still owes
(* ramstyle = "M20K, no_rw_check" *) reg [63:0] mem [0:127];
reg  [63:0] q = 64'd0;

wire        idle    = asked == 2'd0 && !s_rd && !own;
wire        beat    = own && !d_busy;
wire        last    = beat && (&wn[5:0]);
wire [6:0]  wn_next = beat ? wn + 7'd1 : wn;
wire        rd_go   = run && !stop && !s_rd && asked != 2'd2 && rb != N1;
wire        in_last = s_dready && (&rn[5:0]);

assign busy    = pend || run || !idle;
assign s_addr  = BASE + {3'd0, rb, 6'd0};
assign s_burst = 8'd64;

always @(posedge clk) begin
	if (s_dready) mem[rn] <= s_dout;
	q <= mem[wn_next];
end

always @(posedge clk) begin
	if (a_we && !a_busy) a_left <= ((a_left == 8'd0) ? a_burst : a_left) - 8'd1;
	if (s_rd && !s_busy) begin s_rd <= 1'b0; rb <= rb + 20'd1; end
	if (rd_go) s_rd <= 1'b1;
	asked <= asked + {1'b0, rd_go} - {1'b0, last};
	full  <= full + {1'b0, in_last} - {1'b0, last};
	if (s_dready) rn <= rn + 7'd1;
	wn <= wn_next;
	if (last) begin own <= 1'b0; wb <= wb + 20'd1; end
	else if (!own && full != 2'd0 && !a_rd && !a_we && a_left == 8'd0) own <= 1'b1;
	if (start) pend <= 1'b1;
	if (pend && !run && idle) begin
		pend <= 1'b0; run <= 1'b1; rb <= N0; wb <= N0; rn <= 7'd0; wn <= 7'd0;
	end
	if (run && idle && rb == N1) run <= 1'b0;
	if (stop) begin pend <= 1'b0; run <= 1'b0; end
	if (rst) begin
		pend <= 1'b0; run <= 1'b0; s_rd <= 1'b0; asked <= 2'd0; full <= 2'd0; own <= 1'b0; a_left <= 8'd0;
		rn <= 7'd0; wn <= 7'd0;
	end
end

assign a_busy  = own | d_busy;
assign d_rd    = a_rd & ~own;
assign d_we    = own | a_we;
assign d_addr  = own ? BASE + {3'd0, wb, 6'd0} : a_addr;
assign d_burst = own ? 8'd64 : a_burst;
assign d_din   = own ? q : a_din;
assign d_be    = own ? 8'hFF : a_be;
endmodule

`default_nettype wire
