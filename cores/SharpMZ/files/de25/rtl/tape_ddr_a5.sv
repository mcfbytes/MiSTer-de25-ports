// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  tape_ddr_a5.sv -- the CMT's 64 KB tape data buffer in the DE25-Nano's DDR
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

// In place of rtl/tape_ddr.sv, with its name, ports, address map and rules. Port A keeps two lines and reads the next
// one ahead of the CMT, because this board's DDR answers about 2.5 times later (de25/NOTES.md, "The tape buffer").
module tape_ddr
(
	input             clk,
	input             reset,

	input      [15:0] a_addr,
	input             a_we,
	input       [7:0] a_din,
	output      [7:0] a_dout,
	output            a_ready,

	input      [15:0] b_addr,
	input             b_we,
	input             b_rd,
	input       [7:0] b_din,
	output      [7:0] b_dout,
	output            b_busy,

	output            DDRAM_CLK,
	input             DDRAM_BUSY,
	output      [7:0] DDRAM_BURSTCNT,
	output reg [28:0] DDRAM_ADDR,
	input      [63:0] DDRAM_DOUT,
	input             DDRAM_DOUT_READY,
	output reg        DDRAM_RD,
	output reg [63:0] DDRAM_DIN,
	output reg  [7:0] DDRAM_BE,
	output reg        DDRAM_WE
);

assign DDRAM_CLK      = clk;
assign DDRAM_BURSTCNT = 8'd1;

wire [28:0] base = 29'h06000000;                   // byte 0x30000000 / 8

// Read caches: lines 0 and 1 are port A's, line 2 is port B's.
reg  [63:0] lines[3];
reg  [12:0] tag[3];
reg   [2:0] val = 0;

wire [12:0] a_tag  = a_addr[15:3];
wire [12:0] a_next = a_tag + 1'd1;
wire        hit_0  = val[0] & (tag[0] == a_tag);
wire        hit_1  = val[1] & (tag[1] == a_tag);
wire        hit_a  = hit_0 | hit_1;
wire        have_n = (val[0] & (tag[0] == a_next)) | (val[1] & (tag[1] == a_next));
wire        hit_b  = val[2] & (tag[2] == b_addr[15:3]);
wire [63:0] a_line = hit_1 ? lines[1] : lines[0];
assign a_dout = a_line[{a_addr[2:0], 3'b000} +: 8];
assign b_dout = lines[2][{b_addr[2:0], 3'b000} +: 8];

// Pending writes.
reg         wa_pend = 0, wb_pend = 0;
reg  [15:0] wa_addr, wb_addr;
reg   [7:0] wa_data, wb_data;
reg         a_we_l = 0;
wire        a_take = a_we & ~a_we_l;
wire        b_take = b_we & ~wb_pend;

assign a_ready = hit_a & ~wa_pend;
assign b_busy  = wb_pend | (b_rd & ~hit_b);

localparam S_IDLE = 0, S_WR = 1, S_RD = 2, S_RDATA = 3;
reg  [1:0] state = S_IDLE;
reg  [1:0] rd_line;                                 // the line the read in flight fills
reg [12:0] rd_tag;
reg        wr_is_b;

// Update a cached line with a written byte.
function automatic [63:0] put(input [63:0] old, input [2:0] lane, input [7:0] v);
	put = old;
	put[{lane, 3'b000} +: 8] = v;
endfunction

integer i;
always @(posedge clk) begin
	a_we_l <= a_we;
	if (reset) begin
		state <= S_IDLE; DDRAM_RD <= 0; DDRAM_WE <= 0;
		wa_pend <= 0; wb_pend <= 0; val <= 0;
	end
	else begin
		case (state)
		S_IDLE:
			if (wb_pend | wa_pend) begin
				wr_is_b    <= wb_pend;
				DDRAM_ADDR <= base + (wb_pend ? wb_addr[15:3] : wa_addr[15:3]);
				DDRAM_DIN  <= {8{wb_pend ? wb_data : wa_data}};
				DDRAM_BE   <= 8'd1 << (wb_pend ? wb_addr[2:0] : wa_addr[2:0]);
				DDRAM_WE   <= 1;
				state      <= S_WR;
			end
			else if ((b_rd & ~hit_b) | ~hit_a | ~have_n) begin
				if (b_rd & ~hit_b) begin
					rd_line <= 2'd2; rd_tag <= b_addr[15:3]; DDRAM_ADDR <= base + b_addr[15:3];
				end
				else begin                                    // the CMT's line, else the one after it, into the line not in use
					rd_line <= {1'b0, hit_0}; rd_tag <= hit_a ? a_next : a_tag; DDRAM_ADDR <= base + (hit_a ? a_next : a_tag);
				end
				DDRAM_RD <= 1;
				state    <= S_RD;
			end
		S_WR:
			if (~DDRAM_BUSY) begin
				DDRAM_WE <= 0;
				if (wr_is_b) wb_pend <= 0; else wa_pend <= 0;
				state <= S_IDLE;
			end
		S_RD:
			if (~DDRAM_BUSY) begin DDRAM_RD <= 0; state <= S_RDATA; end
		S_RDATA:
			if (DDRAM_DOUT_READY) begin
				// A write that came while the read was in flight may be missing from it: drop the line, read it again.
				lines[rd_line] <= DDRAM_DOUT; tag[rd_line] <= rd_tag; val[rd_line] <= ~(wa_pend | wb_pend | a_take | b_take);
				state <= S_IDLE;
			end
		endcase

		// Take writes; the caches see them at once, except the line a read fills in this clock (dropped above).
		if (a_take) begin wa_pend <= 1; wa_addr <= a_addr; wa_data <= a_din; end
		if (b_take) begin wb_pend <= 1; wb_addr <= b_addr; wb_data <= b_din; end
		for (i = 0; i < 3; i = i + 1)
			if (!(state == S_RDATA && DDRAM_DOUT_READY && rd_line == i)) begin
				if      (b_take && val[i] && tag[i] == b_addr[15:3]) lines[i] <= put(lines[i], b_addr[2:0], b_din);
				else if (a_take && val[i] && tag[i] == a_tag)        lines[i] <= put(lines[i], a_addr[2:0], a_din);
			end
		if (a_take & b_take) val <= 0;                       // both in one clock: drop the lines, read them again
	end
end

endmodule
