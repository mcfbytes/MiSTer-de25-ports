// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  gba_fbw.sv -- the 2x frame buffer's writes as bursts on the DE25-Nano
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

// The core writes two lines of the 2x picture at once, one 8-byte word of each in turn. This gathers 8 words of each
// line and hands ddram.sv two bursts of 8: 60 a line, not 480 single writes (de25/NOTES.md, "Memory plan").
module gba_fbw
(
	input  wire        clk,

	// ddram.sv's channel 5: a one-clock request, answered when the word is stored
	input  wire        req,
	input  wire [27:1] addr,
	input  wire [63:0] din,
	output reg         ready,

	// a burst: its first word's address, its words by `beat`, and `pop` with the last one
	output wire        valid,
	output wire [27:1] burst_addr,
	input  wire  [2:0] beat,
	output wire [63:0] dout,
	input  wire        pop
);

// a word's place: addr[5:3] in the burst, addr[11] the odd line; two banks, one filling while the other leaves
(* ramstyle = "MLAB, no_rw_check" *) reg [63:0] mem [0:31];
reg [27:1] base[0:1];
reg  [1:0] full  = 0;
reg        wbank = 0, rbank = 0, rodd = 0, rq = 0;

wire take = (req | rq) & ~full[wbank];

always @(posedge clk) begin
	rq    <= (req | rq) & ~take;
	ready <= take;

	if (pop) begin
		rodd <= ~rodd;
		if (rodd) begin
			full[rbank] <= 0;
			rbank       <= ~rbank;
		end
	end

	if (take) begin
		base[wbank] <= {addr[27:12], 1'b0, addr[10:6], 5'd0};
		if (addr[11] & (&addr[5:3])) begin
			full[wbank] <= 1;
			wbank       <= ~wbank;
		end
	end
end

always @(posedge clk) if (take) mem[{wbank, addr[11], addr[5:3]}] <= din;

assign valid      = full[rbank];
assign burst_addr = base[rbank] | {16'd0, rodd, 10'd0};
assign dout       = mem[{rbank, rodd, beat}];

endmodule

`default_nettype wire
