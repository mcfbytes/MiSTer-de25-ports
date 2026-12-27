// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  arm_rom_store.sv -- the 2600 ARM mappers' cartridge ROM, kept in block RAM
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

`default_nettype none

// 128 KB between the ARM's two 2 KB caches and the image in SDRAM, whose first word comes sooner than the DE10's DDR sends
// it. The 96 KB of cartridge RAM no ARM mapper reaches, and 32 KB more (de25/NOTES.md, "The ARM's ROM").
module arm_rom_store
(
	input  wire         clk,
	input  wire         reset,
	input  wire         run,         // an ARM mapper is selected and its ROM is loaded
	input  wire         refill,      // start again: whatever used the cartridge RAM meanwhile may have written there
	input  wire  [20:0] rom_size,
	input  wire         keep,        // `line` is still being read: start nothing
	input  wire         yield,       // the mapper's DMA is running: bring in no line of our own

	// a 32-byte line for a cache, or a word for the mapper's DMA
	input  wire         req,         // taken when ready
	input  wire         req_dma,
	input  wire  [19:2] req_addr,    // the word that is waited for
	input  wire   [5:0] req_ord,     // the words wanted after it (a78_line_order)
	output wire         ready,
	input  wire  [16:5] peek,        // the line asked for next, if any: its tag is read a clock ahead
	input  wire         next_req,    // a line will be asked for at req_addr as soon as it can: it may be sent for early
	output reg          early,       // it was: the next request must be that one
	output reg          early_dma,
	output reg          line_done,
	output wire         dma_done,
	output reg  [255:0] line,
	output reg    [7:0] got,         // the words of `line` that are here
	output wire         word_we,     // a word of the line, on its way into `line`
	output wire   [2:0] word_no,
	output wire  [31:0] word,
	output wire  [63:0] dma_data,

	// a line from the SDRAM controller, in its clock's time: each word stands long after its toggle
	output reg          ln_req,
	output reg   [19:2] ln_addr,
	output reg    [5:0] ln_ord,
	input  wire         ln_tog,
	input  wire  [31:0] ln_w0,
	input  wire  [31:0] ln_w1,

	// the cartridge RAM's ARM port: a read's data comes the clock after it is accepted
	output wire         ram_rd,
	output wire         ram_wr,
	output wire  [14:0] ram_addr,
	output wire  [31:0] ram_wdata,
	input  wire         ram_accepted,
	input  wire  [31:0] ram_rdata,

	output wire         filled       // every line has been brought in once
);
	localparam [2:0] S_IDLE = 3'd0, S_TAG = 3'd1, S_READ = 3'd2, S_LAST = 3'd3, S_LINE = 3'd4, S_WRITE = 3'd5;
	reg  [2:0] st = S_IDLE;

	reg [19:5] cur = 15'd0;          // the line in hand
	reg  [2:0] cur_w = 3'd0;         // its word that is waited for
	reg        cur_dma = 1'b0, cur_fill = 1'b0;
	reg        dma_wait = 1'b0;
	reg  [2:0] dma_w = 3'd0;         // the DMA's word
	reg        dma_gone = 1'b0;      // the ROM has gone: the DMA ends with what is in `line`
	reg        fill_ok = 1'b0;       // no refill was asked for since this line of it began
	reg  [2:0] w = 3'd0, w_q = 3'd0;
	reg        rd_q = 1'b0, rd_x = 1'b0;
	reg [12:0] fill_ptr = 13'd0;     // lines below it are in the store; bit 12: all of them
	reg        held = 1'b0;          // `line` is a whole line, of address `cur`

	// words owed by the SDRAM controller: a line's 8, and 8 more when the next was asked for early
	reg  [4:0] owed = 5'd0;
	reg        drop = 1'b0;          // nobody wants them any more
	reg        tog = 1'b0, tog_seen = 1'b0, odd = 1'b0;
	reg  [2:0] rx_n = 3'd0;          // words of this line that came
	wire       rx = tog != tog_seen;
	wire       rx_we = rx && !drop && st == S_LINE;
	initial begin
		ln_req = 1'b0;
		early = 1'b0;
		early_dma = 1'b0;
		ln_addr = 18'd0;
		ln_ord = 6'o21;
	end

	assign filled = fill_ptr[12];
	wire   same = held && cur == req_addr[19:5];
	// the DMA walks a line word by word, and may have them as they come
	wire   dma_near = req_dma && cur == req_addr[19:5] && (st == S_LINE || st == S_READ || st == S_LAST);
	// a line on its way into the store gives up when another is wanted: its tag is not valid before its last word is in
	assign ready = run && !keep && !drop && (st == S_IDLE || (st == S_WRITE && !cur_fill) || dma_near);

	// the first quarter of the store is the RAM of its own: the cartridge RAM's first 32 KB belong to the mapper
	wire        own = cur[16:15] == 2'd0;
	wire [14:0] addr = {cur[16:5], w};
	wire        in_store = run && (cur[16:5] < fill_ptr);

	wire        own_go = own && (st == S_READ || st == S_WRITE);
	wire        port_go = !own && ram_accepted;
	wire        step = own_go || port_go;

	// bit 3: the line is whole
	reg  [3:0] tag_q;
	reg [16:5] tag_a = 12'd0;        // the line it is of
	(* ramstyle = "M20K, no_rw_check" *) reg [3:0] tag [0:4095];
	integer i;
	initial for (i = 0; i < 4096; i = i + 1) tag[i] = 4'd0;
	wire [16:5] tag_ra = st == S_TAG ? cur[16:5] : peek;
	wire        tag_we = st == S_WRITE && (w == 3'd0 || (w == 3'd7 && step)) && run;
	always @(posedge clk) begin
		if (tag_we) tag[cur[16:5]] <= {w == 3'd7, cur[19:17]};
		tag_q <= tag[tag_ra];
		tag_a <= tag_ra;
	end

	wire [31:0] own_q;
	cache_ram #(.ADDR_WIDTH(13), .DATA_WIDTH(32)) first_quarter (
		.clk_i(clk), .addr_i(addr[12:0]), .wren_i(own_go && st == S_WRITE), .wdata_i(ram_wdata), .q_o(own_q)
	);

	assign ram_rd = st == S_READ && !own;
	assign ram_wr = st == S_WRITE && !own && run;
	assign ram_addr = addr;
	assign ram_wdata = line[w*32 +: 32];

	assign word_we = rd_q || rx_we;
	wire [2:0] rx_off;
	reg  [5:0] cur_ord = 6'o21;
	a78_line_order order(.n(rx_n), .ord(cur_ord), .off(rx_off));
	assign word_no = rd_q ? w_q : cur_w + rx_off;
	assign word = rd_q ? (rd_x ? own_q : ram_rdata) : odd ? ln_w1 : ln_w0;
	assign dma_done = dma_gone || (dma_wait && got[dma_w]);
	assign dma_data = {2{line[dma_w*32 +: 32]}};

	// while a line comes in, the next miss: not in the store either, so its line can follow without a gap
	reg         tag_ok = 1'b0;       // tag_q was not read while the same tag was written, and it is not written now
	wire        look = tag_ok && tag_a == req_addr[16:5] && !(tag_we && req_addr[16:5] == cur[16:5]);
	wire        next_in = {1'b0, req_addr[16:5]} < fill_ptr && tag_q == {1'b1, req_addr[19:17]};
	wire        ask_early = st == S_LINE && !cur_fill && !early && !drop && next_req && look && !next_in &&
		req_addr[19:5] != cur && owed != 5'd0 && owed < 5'd8;

	// more of the ROM to bring in: 4096 lines, or the ROM's end
	wire more = run && !fill_ptr[12];
	wire last_word = word_we && &(got | (8'd1 << word_no));
	wire kill = reset || !run || refill;   // at a refill the DMA asks again

	always @(posedge clk) begin
		line_done <= 1'b0;
		dma_gone <= !run && !reset;
		rd_q <= st == S_READ && step;
		rd_x <= own;
		w_q <= w;
		tag_ok <= !(tag_we && tag_ra == cur[16:5]);

		tog <= ln_tog;
		tog_seen <= tog;
		if (rx) begin
			odd <= ~odd;
			rx_n <= rx_n + 3'd1;
			owed <= owed - 5'd1;
		end
		if (word_we) begin
			line[word_no*32 +: 32] <= word;
			got[word_no] <= 1'b1;
		end
		if (last_word) begin
			held <= 1'b1;
			line_done <= !cur_fill && !cur_dma;
		end
		if (dma_done) dma_wait <= 1'b0;
		if (ask_early) begin
			ln_req <= ~ln_req;
			ln_addr <= req_addr;
			ln_ord <= req_ord;
			owed <= owed + (rx ? 5'd7 : 5'd8);
			early <= 1'b1;
			early_dma <= req_dma;
		end

		case (st)
			// the tag was not at hand when the line was asked for
			S_TAG: if (tag_ok && tag_a == cur[16:5]) begin
				if (in_store && tag_q == {1'b1, cur[19:17]}) st <= S_READ;
				else begin
					st <= S_LINE;
					ln_req <= ~ln_req;
					ln_addr <= {cur, cur_w};
					ln_ord <= cur_ord;
					owed <= 5'd8;
				end
			end

			S_READ: if (step) begin
				w <= w + 3'd1;
				if (w == 3'd7) st <= S_LAST;
			end

			// the last word lands in `line` on the edge that ends this state
			S_LAST: st <= S_IDLE;

			S_LINE: if (last_word) begin
				w <= 3'd0;
				st <= (cur_fill || (in_store && !early && !ask_early && !next_req)) ? S_WRITE : S_IDLE;
			end

			S_WRITE: if (step || !run) begin
				w <= w + 3'd1;
				if (w == 3'd7) begin
					if (cur_fill && fill_ok) fill_ptr <= fill_ptr + 13'd1;
					st <= S_IDLE;
				end
			end

			default: ;
		endcase

		if (ready && req) begin
			if (req_dma) begin
				dma_wait <= 1'b1;
				dma_w <= req_addr[4:2];
			end
			if (same) begin
				if (!req_dma) line_done <= 1'b1;
			end else if (!dma_near) begin
				cur_dma <= req_dma;
				cur_w <= req_addr[4:2];
				cur <= req_addr[19:5];
				cur_fill <= 1'b0;
				held <= 1'b0;
				got <= 8'd0;
				w <= 3'd0;
				early <= 1'b0;
				cur_ord <= early ? ln_ord : req_ord;
				if (early) st <= S_LINE;
				else if (!look) st <= S_TAG;
				else if (next_in) st <= S_READ;
				else begin
					st <= S_LINE;
					ln_req <= ~ln_req;
					ln_addr <= req_addr;
					ln_ord <= req_ord;
					owed <= 5'd8;
				end
			end
		end else if (st == S_IDLE && more && !keep && !yield && !drop) begin
			if ({3'd0, fill_ptr[11:0], 5'd0} >= rom_size) fill_ptr[12] <= 1'b1;
			else begin
				cur <= {3'd0, fill_ptr[11:0]};
				cur_w <= 3'd0;
				cur_ord <= 6'o21;
				ln_ord <= 6'o21;
				cur_fill <= 1'b1;
				fill_ok <= 1'b1;
				held <= 1'b0;
				got <= 8'd0;
				ln_req <= ~ln_req;
				ln_addr <= {3'd0, fill_ptr[11:0], 3'd0};
				owed <= 5'd8;
				w <= 3'd0;
				st <= S_LINE;
			end
		end

		if (!run || refill) begin
			fill_ptr <= 13'd0;
			fill_ok <= 1'b0;
		end
		if (reset) fill_ptr <= 13'd0;
		// words still owed are let past before anything else is asked for
		if (kill) begin
			st <= S_IDLE;
			held <= 1'b0;
			line_done <= 1'b0;
			dma_wait <= 1'b0;
			early <= 1'b0;
			drop <= 1'b1;
		end else if (drop && owed == 5'd0) drop <= 1'b0;
	end
endmodule

`default_nettype wire
