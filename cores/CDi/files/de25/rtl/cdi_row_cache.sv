// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  cdi_row_cache.sv -- a macroblock worker's picture memory port, DE25-Nano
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


// Stands in for the DDR side of rtl/vmpeg/fmv/macroblock_worker.sv under MISTER_DE25 (de25/NOTES.md, "MPEG decoder
// memory"). Upstream's cache, 8 entries of 3 words replaced in turn, that also reads the next picture row ahead and
// answers as soon as the word asked for is back. A row of the picture being built is read to the end of its 32-byte line.
// CONTRACT. The CPU's port: a command is taken when valid and ready; its answer comes on rsp (rdata at the same time),
// one at a time, and ready stays low until then. The firmware clears the cache before each block and reads a pixel
// before it writes it, so a word read ahead is never one this CPU changed since. ddr takes a command when its busy is
// low and answers in command order.
`include "bus.svh"

module cdi_row_cache (
	input  wire        clk,
	input  wire        reset,           // the CPU's: forgets the open answer and the entries, never a read on its way

	input  wire        valid,           // a command to the picture memory (region 5)
	output wire        ready,
	input  wire        write,
	input  wire [27:0] address,         // bytes
	input  wire [31:0] data,
	input  wire  [3:0] mask,
	output reg         rsp,             // a read's answer
	output wire [31:0] rdata,

	input  wire        invalidate,

	ddr_if.to_host     ddr
);

// 0011 as the DE10's core: the pictures sit at 0x30000000
localparam [3:0] DDR_CORE_BASE = 4'b0011;

initial rsp = 1'b0;

/////////////////////////////// the entries ///////////////////////////////

reg  [20:0] tag [0:7];
reg   [7:0] used = '0;                  // may answer
reg   [7:0] filling = '0;               // words still to come: the slot is not given away
reg   [7:0] ahead = '0;                 // read ahead and not asked for yet
reg   [1:0] last [0:7];                 // the entry's last word: 0 to 2
reg   [2:0] slot = '0;                  // the next to replace

(* ramstyle = "MLAB, no_rw_check" *) reg [63:0] mem [0:31];
reg  [63:0] mem_q;
reg         half = 1'b0;
assign rdata = half ? mem_q[63:32] : mem_q[31:0];

wire [20:0] word = address[23:3];
reg  [20:0] off;                        // the word's place in an entry
reg         hit;
reg   [2:0] hit_i;
reg   [1:0] hit_w;
always @* begin
	hit   = 1'b0;
	hit_i = 3'd0;
	hit_w = 2'd0;
	off   = 21'd0;
	for (int i = 0; i < 8; i++) begin
		off = word - tag[i];
		if (used[i] && off[20:2] == 19'd0 && off[1:0] <= last[i]) begin
			hit   = 1'b1;
			hit_i = 3'(i);
			hit_w = off[1:0];
		end
	end
end

/////////////////////////////// the reads on their way ////////////////////

reg   [2:0] fq [0:3];                   // their slots, in order
reg   [2:0] fq_w = '0, fq_r = '0;
reg   [1:0] got = 2'd0;                 // words the oldest has
wire  [2:0] fq_n = fq_w - fq_r;
wire  [2:0] fslot = fq[fq_r[1:0]];

/////////////////////////////// the open answer ///////////////////////////

reg         w_open = 1'b0;              // the CPU waits
reg         w_miss = 1'b0;              // and its row is not asked for yet
reg   [2:0] w_i = '0;
reg   [1:0] w_w = '0;
reg  [24:0] w_a = '0;                   // {address[27:24], word}
wire        w_have = !filling[w_i] || (fslot == w_i && got > w_w);
wire        w_done = w_open && !w_miss && w_have;
wire  [4:0] mem_ra = w_open ? {w_w, w_i} : {hit_w, hit_i};      // one read port

/////////////////////////////// the command registers towards the memory ///

reg         wr = 1'b0, rd = 1'b0;
reg  [24:0] wr_a = '0, rd_a = '0;
reg  [63:0] wr_d = '0;
reg   [1:0] rd_n = 2'd3;                // words

assign ddr.write      = wr;             // the write first: a later read may be of the same word
assign ddr.read       = rd && !wr;
assign ddr.addr       = {DDR_CORE_BASE, wr ? wr_a : rd_a};
assign ddr.wdata      = wr_d;
assign ddr.burstcnt   = wr ? 8'd1 : {6'd0, rd_n};
assign ddr.byteenable = 8'hff;
assign ddr.acquire    = wr || rd;

assign ready = !w_open && !(valid && write && wr);
wire   take  = valid && ready;
wire   take_r = take && !write;
wire   take_w = take && write;

/////////////////////////////// the row ahead /////////////////////////////

// A new row is a miss, or the first use of a row read ahead. One picture line past the last, second or third last such
// address (a block reads up to two pictures in turn) means the same step again: that row is read ahead.
reg         ev = 1'b0;
reg  [24:0] ev_a = '0;
reg  [20:0] h1 = '0, h2 = '0, h3 = '0;
reg   [2:0] h_v = '0;
wire [20:0] d1 = ev_a[20:0] - h1, d2 = ev_a[20:0] - h2, d3 = ev_a[20:0] - h3;
wire        s1 = h_v[0] && d1[20:7] == 14'd0 && d1[6:3] != 4'd0;    // 8 to 127 words
wire        s2 = h_v[1] && d2[20:7] == 14'd0 && d2[6:3] != 4'd0;
wire        s3 = h_v[2] && d3[20:7] == 14'd0 && d3[6:3] != 4'd0;
wire  [6:0] step = s1 ? d1[6:0] : s2 ? d2[6:0] : d3[6:0];
reg         pf = 1'b0;
reg  [24:0] pf_a = '0;

wire        room = !rd && !filling[slot] && !fq_n[2];
wire        ask_w = w_open && w_miss && room;
wire        ask_p = !(w_open && w_miss) && pf && room;

// Up to 255 words after this command's last write: a row being built, 8 or 16 bytes from an aligned address. ddr_ll makes
// a read of two lines wait for every write in its 4 KiB, so stop at the line's end. A wrong guess costs only a new miss.
reg         own_v = 1'b0;
reg  [20:0] own_a = '0;
wire [20:0] w_d = w_a[20:0] - own_a, p_d = pf_a[20:0] - own_a;
wire        w_own = own_v && w_d[20:8] == 13'd0, p_own = own_v && p_d[20:8] == 13'd0;
wire  [1:0] w_last = (w_own && w_a[1])  ? {1'b0, !w_a[0]}  : 2'd2;
wire  [1:0] p_last = (p_own && pf_a[1]) ? {1'b0, !pf_a[0]} : 2'd2;
wire  [1:0] a_last = ask_w ? w_last : p_last;

always @(posedge clk) begin
	rsp  <= 1'b0;
	ev   <= 1'b0;
	mem_q <= mem[mem_ra];

	if (!ddr.busy) begin
		wr <= 1'b0;
		if (!wr) rd <= 1'b0;
	end

	if (ddr.rdata_ready) begin
		mem[{got, fslot}] <= ddr.rdata;
		got <= got + 2'd1;
		if (got == last[fslot]) begin
			got <= 2'd0;
			filling[fslot] <= 1'b0;
			fq_r <= fq_r + 3'd1;
		end
	end

	// upstream's byte merge: the write goes out with the last byte of the 64-bit word, whole
	if (take_w) begin
		wr_a <= address[27:3];
		own_a <= word;
		own_v <= 1'b1;
		if (address[2]) begin
			wr <= mask[3];
			for (int j = 0; j < 4; j++) if (mask[j]) wr_d[32 + 8*j +: 8] <= data[8*j +: 8];
		end else
			for (int j = 0; j < 4; j++) if (mask[j]) wr_d[8*j +: 8] <= data[8*j +: 8];
	end

	if (take_r) begin
		half <= address[2];
		w_i  <= hit_i;
		w_w  <= hit ? hit_w : 2'd0;
		w_a  <= address[27:3];
		if (hit && !filling[hit_i]) rsp <= 1'b1;
		else begin
			w_open <= 1'b1;
			w_miss <= !hit;
		end
		if (!hit || ahead[hit_i]) begin
			ev   <= 1'b1;
			ev_a <= address[27:3];
		end
		if (hit) ahead[hit_i] <= 1'b0;
	end
	if (w_done) begin
		w_open <= 1'b0;
		rsp    <= 1'b1;
	end

	if (ask_w || ask_p) begin
		rd            <= 1'b1;
		rd_a          <= ask_w ? w_a : pf_a;
		rd_n          <= a_last + 2'd1;
		tag[slot]     <= ask_w ? w_a[20:0] : pf_a[20:0];
		last[slot]    <= a_last;
		used[slot]    <= 1'b1;
		filling[slot] <= 1'b1;
		ahead[slot]   <= !ask_w;
		fq[fq_w[1:0]] <= slot;
		fq_w          <= fq_w + 3'd1;
		slot          <= slot + 3'd1;
		if (ask_p || w_a == pf_a) pf <= 1'b0;
	end
	if (ask_w) begin
		w_miss <= 1'b0;
		w_i    <= slot;
		w_w    <= 2'd0;
	end

	// after the lines above: a row ahead asked for in this clock must not be lost
	if (ev) begin
		h1  <= ev_a[20:0]; h2 <= h1; h3 <= h2;
		h_v <= {h_v[1:0], 1'b1};
		if (s1 || s2 || s3) begin
			pf   <= 1'b1;
			pf_a <= {ev_a[24:21], ev_a[20:0] + {14'd0, step}};
		end
	end

	if (invalidate || reset) begin
		used <= '0;
		pf   <= 1'b0;
		ev   <= 1'b0;
		h_v  <= '0;
		own_v <= 1'b0;
	end
	if (reset) begin
		w_open <= 1'b0;
		w_miss <= 1'b0;
		rsp    <= 1'b0;
	end
end

endmodule
