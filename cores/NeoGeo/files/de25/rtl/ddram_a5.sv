// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  ddram_a5.sv -- rtl/mem/ddram.sv for the DE25-Nano (de25/NOTES.md, "ADPCM")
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

// The V ROMs, the CD's PCM RAM and the ROM copy in HPS DDR. The DE10 form less the M1 ROM (m1_rom.sv), with two 8-byte
// lines for each ADPCM-A channel and for ADPCM-B, so only a first byte meets the longer DDR latency of this board.
module ddram
(
	input             DDRAM_CLK,

	input             DDRAM_BUSY,
	output      [7:0] DDRAM_BURSTCNT,
	output     [28:0] DDRAM_ADDR,
	input      [63:0] DDRAM_DOUT,
	input             DDRAM_DOUT_READY,
	output            DDRAM_RD,
	output     [63:0] DDRAM_DIN,
	output      [7:0] DDRAM_BE,
	output            DDRAM_WE,

	input             cache_reset,

	input      [27:0] wraddr,
	input      [15:0] din,
	input             we_byte,     // 0:word write, 1:byte write
	input             we_req,
	output reg        we_ack,

	input      [27:0] rdaddr,      // ADPCM-A, and the 68000's reads of the CD's PCM RAM
	input       [2:0] rdch,        // which ADPCM-A channel asks: 0 to 5, a label only
	output reg  [7:0] dout,
	input             rd_req,
	output reg        rd_ack,

	input      [27:0] rdaddr2,     // ADPCM-B
	output reg  [7:0] dout2,
	input             rd_req2,
	output reg        rd_ack2,

	input      [27:0] cpaddr,
	output reg [63:0] cpdout,
	output reg        cpwr,
	input             cpreq,
	output reg        cpbusy,

	input             quiesce,     // start nothing (any domain)
	output reg        idle         // quiesced and nothing owed
);

initial begin we_ack = 0; rd_ack = 0; rd_ack2 = 0; cpwr = 0; cpbusy = 0; idle = 0; end

reg  [7:0] ram_burst;
reg [63:0] ram_data;
reg [27:3] ram_address;
reg        ram_read = 0;
reg        ram_write = 0;
reg  [7:0] ram_wr_be;

assign DDRAM_BURSTCNT = ram_burst;
assign DDRAM_BE       = ram_wr_be | {8{ram_read}};
assign DDRAM_ADDR     = {4'b0011, ram_address}; // RAM at 0x30000000
assign DDRAM_RD       = ram_read;
assign DDRAM_DIN      = ram_data;
assign DDRAM_WE       = ram_write;

// line {channel, address bit 3} holds 8 bytes; channel 6 is ADPCM-B
(* ramstyle = "MLAB, no_rw_check" *) reg [63:0] lines [0:15];
reg [27:4] tag [0:15];
reg [15:0] valid = 0;

localparam [2:0] S_IDLE = 0, S_LOOK = 1, S_HIT = 2, S_NEXT = 3, S_FILL = 4, S_WRITE = 5, S_COPY = 6;
reg  [2:0] state = S_IDLE;
reg        b;                 // the request at hand: 0 ADPCM-A, 1 ADPCM-B
reg  [2:0] ch;
reg [27:0] a;                 // its byte address
reg [27:3] fill;              // the line the next beat fills
reg        demand;            // that line is the one asked for
reg        last;              // no beat after this one
reg [63:0] q;
reg        old_cpreq = 0;
reg  [6:0] cpcnt;
reg  [1:0] quiesce_s = 0;

wire [27:3] a_next = a[27:3] + 1'd1;
wire  [3:0] idx    = {ch, a[3]};
wire  [3:0] idx_n  = {ch, a_next[3]};
wire        busy   = (ram_read | ram_write) & DDRAM_BUSY;

always @(posedge DDRAM_CLK) begin
	quiesce_s <= {quiesce_s[0], quiesce};
	idle      <= quiesce_s[1] & (state == S_IDLE) & ~ram_read & ~ram_write;

	cpwr <= 0;
	if (~DDRAM_BUSY) begin
		ram_read  <= 0;
		ram_write <= 0;
	end

	q <= lines[idx];

	case (state)
		S_IDLE:
			if (busy | quiesce_s[1]) ;
			else if (we_ack != we_req) begin
				ram_data    <= we_byte ? {8{din[7:0]}} : {4{din}};
				ram_address <= wraddr[27:3];
				ram_write   <= 1;
				ram_burst   <= 1;
				ram_wr_be   <= we_byte ? (8'd1<<{wraddr[2:0]}) : (8'd3<<{wraddr[2:1],1'b0});
				state       <= S_WRITE;
			end
			else if (rd_req != rd_ack) begin
				b     <= 0;
				ch    <= rdch;
				a     <= rdaddr;
				state <= S_LOOK;
			end
			else if (rd_req2 != rd_ack2) begin
				b     <= 1;
				ch    <= 3'd6;
				a     <= rdaddr2;
				state <= S_LOOK;
			end
			else begin
				cpbusy    <= 0;
				old_cpreq <= cpreq;
				if (~old_cpreq & cpreq) begin
					ram_address <= cpaddr[27:3];
					ram_burst   <= 128;
					ram_read    <= 1;
					cpcnt       <= 127;
					cpbusy      <= 1;
					state       <= S_COPY;
				end
			end

		// a write is taken when the bus drops its busy, as on the DE10; every line is stale after it
		S_WRITE: if (~DDRAM_BUSY) begin
				valid  <= 0;
				we_ack <= we_req;
				state  <= S_IDLE;
			end

		S_LOOK: if (valid[idx] && tag[idx] == a[27:4]) state <= S_HIT;
			else begin
				ram_address <= a[27:3];
				ram_burst   <= 2;
				ram_read    <= 1;
				fill        <= a[27:3];
				demand      <= 1;
				last        <= 0;
				state       <= S_FILL;
			end

		S_HIT: begin
				if (b) begin dout2 <= q[{a[2:0],3'b000} +:8]; rd_ack2 <= rd_req2; end
				else   begin dout  <= q[{a[2:0],3'b000} +:8]; rd_ack  <= rd_req;  end
				state <= S_NEXT;
			end

		// the byte is out: have the next line ready before the channel gets there
		S_NEXT: if (valid[idx_n] && tag[idx_n] == a_next[27:4]) state <= S_IDLE;
			else begin
				ram_address <= a_next;
				ram_burst   <= 1;
				ram_read    <= 1;
				fill        <= a_next;
				demand      <= 0;
				last        <= 1;
				state       <= S_FILL;
			end

		S_FILL: if (DDRAM_DOUT_READY) begin
				lines[{ch, fill[3]}] <= DDRAM_DOUT;
				tag[{ch, fill[3]}]   <= fill[27:4];
				valid[{ch, fill[3]}] <= 1;
				if (demand) begin
					if (b) begin dout2 <= DDRAM_DOUT[{a[2:0],3'b000} +:8]; rd_ack2 <= rd_req2; end
					else   begin dout  <= DDRAM_DOUT[{a[2:0],3'b000} +:8]; rd_ack  <= rd_req;  end
				end
				fill   <= fill + 1'd1;
				demand <= 0;
				last   <= 1;
				if (last) state <= S_IDLE;
			end

		S_COPY: if (DDRAM_DOUT_READY) begin
				cpwr   <= 1;
				cpcnt  <= cpcnt - 1'd1;
				cpdout <= DDRAM_DOUT;
				if (!cpcnt) state <= S_IDLE;
			end

		default: state <= S_IDLE;
	endcase

	if (cache_reset) valid <= 0;
end

endmodule
