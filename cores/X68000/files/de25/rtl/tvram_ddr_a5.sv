// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  tvram_ddr_a5.sv -- the text video RAM on the DE25-Nano (de25/NOTES.md, "Memory plan")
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

// rtl/memory/tvram_ddr.sv's module and ports, with a cache for the CPU's reads: this board's DDR answers later than
// the DE10's. Fills, copies and writes run as there; a cached read is acknowledged as late as the DE10's DDR does.
module tvram_ddr (
	input  wire         rclk,
	input  wire         vclk,
	input  wire         ram_ce,
	input  wire         rst_n,

	input  wire  [17:0] cpu_addr,
	input  wire  [15:0] cpu_wdat,
	input  wire         cpu_rd,
	input  wire   [1:0] cpu_wr,
	input  wire   [1:0] cpu_rmw,
	input  wire  [15:0] cpu_rmwmask,
	output logic [15:0] cpu_rdat,
	output wire         cpu_ack,

	input  wire  [16:0] cpy_src,
	input  wire  [16:0] cpy_dst,
	input  wire   [3:0] cpy_plane,
	input  wire         cpy_req,
	output logic        cpy_ack,

	input  wire  [21:0] t0_addr,
	input  wire         t0_rd,
	output wire  [15:0] t0_rdat0,
	output wire  [15:0] t0_rdat1,
	output wire  [15:0] t0_rdat2,
	output wire  [15:0] t0_rdat3,
	input  wire  [21:0] t1_addr,
	input  wire         t1_rd,
	output wire  [15:0] t1_rdat0,
	output wire  [15:0] t1_rdat1,
	output wire  [15:0] t1_rdat2,
	output wire  [15:0] t1_rdat3,

	output wire         DDRAM_CLK,
	output logic  [7:0] DDRAM_BURSTCNT,
	output logic [28:0] DDRAM_ADDR,
	output logic [63:0] DDRAM_DIN,
	output logic  [7:0] DDRAM_BE,
	output logic        DDRAM_RD,
	output logic        DDRAM_WE,
	input  wire  [63:0] DDRAM_DOUT,
	input  wire         DDRAM_DOUT_READY,
	input  wire         DDRAM_BUSY
);

// rclk edges from the first that sees a request to the one that sets its acknowledge, when the cache has the word:
// about the DE10's (de25/NOTES.md, "Text RAM reads"; the bench is owed)
localparam [4:0] READ_EDGES = 5'd15;
localparam [4:0] RMW_EDGES  = 5'd18;

typedef enum logic [3:0] {
	S_RESET,
	S_IDLE,
	S_VID_CMD,
	S_VID_DATA,
	S_CPU_RD_CMD,
	S_CPU_RD_DATA,
	S_CPU_WR_CMD,
	S_CPU_RMW_RD_CMD,
	S_CPU_RMW_RD_DATA,
	S_CPU_RMW_WR_CMD,
	S_CPY_RD_CMD,
	S_CPY_RD_DATA,
	S_CPY_WR_CMD,
	S_PF_LOOK,
	S_PF_DEC,
	S_PF_CMD
} state_t;

state_t state = S_RESET;

logic rst_s0 = 1'b0;
logic rst_s  = 1'b0;
logic [8:0] reset_drain = 9'd0;

/////////////////////////////// the prefetch in flight ///////////////////////

// At most one, and nothing else is out when it is issued: its words come before those of any later read.
logic        pf_busy = 1'b0;
logic        pf_kill = 1'b0;           // its line was written since: drop the words
logic [15:0] pf_a    = 16'd0;          // the next word to come
wire         pf_word   = DDRAM_DOUT_READY & pf_busy;
wire         main_word = DDRAM_DOUT_READY & ~pf_busy;

/////////////////////////////// the video line buffers, as the DE10's ////////

logic [15:0] t0_tag = 16'hffff;
logic [15:0] t1_tag = 16'hffff;
logic        t0_valid = 1'b0;
logic        t1_valid = 1'b0;
logic        fill_t0 = 1'b0;
logic        fill_t1 = 1'b0;
logic [5:0]  fill_count = 6'd0;

wire t0_miss = t0_rd && (!t0_valid || t0_tag != t0_addr[21:6]);
wire t1_miss = t1_rd && (!t1_valid || t1_tag != t1_addr[21:6]);

wire fill_we0 = (state == S_VID_DATA) && main_word && fill_t0 && ram_ce;
wire fill_we1 = (state == S_VID_DATA) && main_word && fill_t1 && ram_ce;

x68k_sdp_mlab #(.AW(6), .DW(64)) t0_line (
	.wclk(rclk), .we(fill_we0), .waddr(fill_count), .wdata(DDRAM_DOUT),
	.rclk(vclk), .raddr(t0_addr[5:0]), .q({t0_rdat3, t0_rdat2, t0_rdat1, t0_rdat0})
);
x68k_sdp_mlab #(.AW(6), .DW(64)) t1_line (
	.wclk(rclk), .we(fill_we1), .waddr(fill_count), .wdata(DDRAM_DOUT),
	.rclk(vclk), .raddr(t1_addr[5:0]), .q({t1_rdat3, t1_rdat2, t1_rdat1, t1_rdat0})
);

/////////////////////////////// the CPU's side ///////////////////////////////

logic        cpu_done = 1'b0;
logic        cpu_hold = 1'b0;          // answered, acknowledged at done_at
logic [4:0]  done_at  = 5'd0;
logic [4:0]  req_cnt  = 5'd0;
logic [1:0]  cpu_lane = 2'd0;
logic [15:0] cpu_wdat_l = 16'd0;
logic [15:0] cpu_mask_l = 16'd0;
logic [1:0]  cpu_be_l = 2'd0;
logic [63:0] rmw_q = 64'd0;            // the word a mask write reads
logic [1:0]  rd_left = 2'd0;
logic        rd_first = 1'b0;

wire cpu_req = cpu_rd || (|cpu_wr) || (|cpu_rmw);
wire cpu_go  = !cpu_done && !cpu_hold;
assign cpu_ack = cpu_done && cpu_req;

function automatic logic [15:0] select_word(input logic [63:0] qword, input logic [1:0] lane);
	case (lane)
		2'd0: select_word = qword[15:0];
		2'd1: select_word = qword[31:16];
		2'd2: select_word = qword[47:32];
		default: select_word = qword[63:48];
	endcase
endfunction

function automatic logic [7:0] lane_be(input logic [1:0] lane, input logic [1:0] be);
	case (lane)
		2'd0: lane_be = {6'd0, be[1], be[0]};
		2'd1: lane_be = {4'd0, be[1], be[0], 2'd0};
		2'd2: lane_be = {2'd0, be[1], be[0], 4'd0};
		default: lane_be = {be[1], be[0], 6'd0};
	endcase
endfunction

function automatic logic [63:0] merge(input logic [63:0] old, input logic [63:0] new_d, input logic [7:0] be);
	for (int i = 0; i < 8; i = i + 1) merge[i*8 +: 8] = be[i] ? new_d[i*8 +: 8] : old[i*8 +: 8];
endfunction

wire [15:0] rmw_w = (select_word(rmw_q, cpu_lane) & ~cpu_mask_l) | (cpu_wdat_l & cpu_mask_l);

/////////////////////////////// the read cache ///////////////////////////////

// 512 words of 64 bits (all four planes), direct mapped: {valid, address[15:9], data}. A read misses unless the
// lookup is for its own address and no write met it in the RAM (look_bad).
(* ramstyle = "M20K, no_rw_check" *) logic [71:0] cache [0:511];
initial for (int i = 0; i < 512; i = i + 1) cache[i] = 72'd0;

wire  [15:0] cpu_w = cpu_addr[17:2];
logic [15:0] pf_t = 16'd0;             // the word a prefetch looks up
wire  [15:0] look_n = (state == S_PF_LOOK) ? pf_t : cpu_w;
logic [15:0] look_a = 16'd0;
logic        look_bad = 1'b1;
logic [71:0] cq = 72'd0;
logic        c_we;
logic [8:0]  c_wa;
logic [71:0] c_wd;

always_ff @(posedge rclk) begin
	if (c_we) cache[c_wa] <= c_wd;
	cq <= cache[look_n[8:0]];
	look_a <= look_n;
	look_bad <= c_we && c_wa == look_n[8:0];
end

wire look_hit = cq[71] && cq[70:64] == look_a[15:9];
wire look_cpu = look_a == cpu_w && !look_bad;
wire look_wr  = look_a == DDRAM_ADDR[15:0] && !look_bad;

logic        pf_dn = 1'b0;             // wanted: the same column one raster down
logic        pf_nx = 1'b0;             // wanted: the next line of four words
logic [15:0] pf_base = 16'd0;
wire         pf_mine = pf_busy && pf_a[15:2] == cpu_w[15:2];

logic        cpy_seen = 1'b0;
logic        cpy_pending = 1'b0;
logic [10:0] cpy_src_l = 11'd0;
logic [10:0] cpy_dst_l = 11'd0;
logic [3:0]  cpy_plane_l = 4'd0;
logic [5:0]  cpy_count = 6'd0;
logic [15:0] rd_a = 16'd0;             // the next word of a CPU read's burst

(* ramstyle = "MLAB, no_rw_check" *) logic [63:0] cpy_buffer [0:31];

// one write port. A prefetched word gives way: the entry keeps what it had.
always_comb begin
	c_we = 1'b0;
	c_wa = DDRAM_ADDR[8:0];
	c_wd = 72'd0;
	case (state)
		S_RESET: begin
			c_we = 1'b1;
			c_wa = reset_drain;
		end
		S_CPU_WR_CMD: if (!DDRAM_WE) begin
			// update the word, or drop it when the lookup cannot say
			c_we = look_hit | ~look_wr;
			if (look_wr) c_wd = {1'b1, DDRAM_ADDR[15:9], merge(cq[63:0], {4{cpu_wdat_l}}, lane_be(cpu_lane, cpu_be_l))};
		end
		S_CPU_RMW_WR_CMD: if (!DDRAM_WE) begin
			c_we = 1'b1;
			c_wd = {1'b1, DDRAM_ADDR[15:9], merge(rmw_q, {4{rmw_w}}, lane_be(cpu_lane, cpu_be_l))};
		end
		S_CPY_WR_CMD: if (!DDRAM_WE) begin
			c_we = 1'b1;
			c_wa = {cpy_dst_l[3:0], cpy_count[4:0]};
		end
		S_CPU_RD_DATA: if (main_word) begin
			c_we = 1'b1;
			c_wa = rd_a[8:0];
			c_wd = {1'b1, rd_a[15:9], DDRAM_DOUT};
		end
		default: ;
	endcase
	if (!c_we && pf_word && !pf_kill) begin
		c_we = 1'b1;
		c_wa = pf_a[8:0];
		c_wd = {1'b1, pf_a[15:9], DDRAM_DOUT};
	end
end

function automatic logic [7:0] plane_be(input logic [3:0] plane);
	plane_be = {{2{plane[3]}}, {2{plane[2]}}, {2{plane[1]}}, {2{plane[0]}}};
endfunction

assign DDRAM_CLK = rclk;

always_ff @(posedge rclk) begin
	rst_s0 <= rst_n;
	rst_s  <= rst_s0;

	if (!rst_s) begin
		state          <= S_RESET;
		reset_drain    <= 9'd0;
		DDRAM_BURSTCNT <= 8'd1;
		DDRAM_ADDR     <= 29'd0;
		DDRAM_DIN      <= 64'd0;
		DDRAM_BE       <= 8'd0;
		DDRAM_RD       <= 1'b0;
		DDRAM_WE       <= 1'b0;
		t0_valid       <= 1'b0;
		t1_valid       <= 1'b0;
		cpu_done       <= 1'b0;
		cpu_hold       <= 1'b0;
		cpy_seen       <= 1'b0;
		cpy_pending    <= 1'b0;
		cpy_ack        <= 1'b0;
		pf_busy        <= 1'b0;
		pf_kill        <= 1'b0;
		pf_dn          <= 1'b0;
		pf_nx          <= 1'b0;
	end else begin
		if (!cpy_req)
			cpy_seen <= 1'b0;
		else if (!cpy_seen) begin
			cpy_seen    <= 1'b1;
			cpy_pending <= 1'b1;
			cpy_src_l   <= cpy_src[10:0];
			cpy_dst_l   <= cpy_dst[10:0];
			cpy_plane_l <= cpy_plane;
		end

		// req_cnt is 1 after the edge that first sees the request
		if (!cpu_req) begin
			cpu_done <= 1'b0;
			cpu_hold <= 1'b0;
			req_cnt  <= 5'd0;
		end else begin
			if (!(&req_cnt)) req_cnt <= req_cnt + 1'd1;
			if (cpu_hold && req_cnt >= done_at) begin
				cpu_done <= 1'b1;
				cpu_hold <= 1'b0;
			end
		end

		if (pf_word) begin
			pf_a <= pf_a + 1'd1;
			if (&pf_a[1:0]) pf_busy <= 1'b0;
		end

		case (state)
		S_RESET: begin
			DDRAM_RD <= 1'b0;
			DDRAM_WE <= 1'b0;
			if (!DDRAM_BUSY) begin
				reset_drain <= reset_drain + 1'd1;
				if (&reset_drain) state <= S_IDLE;
			end
		end

		S_IDLE: begin
			DDRAM_RD <= 1'b0;
			DDRAM_WE <= 1'b0;

			if (t0_miss) begin
				t0_tag         <= t0_addr[21:6];
				t0_valid       <= 1'b0;
				fill_t0        <= 1'b1;
				fill_t1        <= t1_miss && (t1_addr[21:6] == t0_addr[21:6]);
				if (t1_miss && (t1_addr[21:6] == t0_addr[21:6])) begin
					t1_tag   <= t0_addr[21:6];
					t1_valid <= 1'b0;
				end
				fill_count     <= 6'd0;
				DDRAM_ADDR     <= {13'd0, t0_addr[15:6], 6'd0};
				DDRAM_BURSTCNT <= 8'd64;
				DDRAM_BE       <= 8'hff;
				DDRAM_RD       <= 1'b1;
				state          <= S_VID_CMD;
			end else if (t1_miss) begin
				t1_tag         <= t1_addr[21:6];
				t1_valid       <= 1'b0;
				fill_t0        <= 1'b0;
				fill_t1        <= 1'b1;
				fill_count     <= 6'd0;
				DDRAM_ADDR     <= {13'd0, t1_addr[15:6], 6'd0};
				DDRAM_BURSTCNT <= 8'd64;
				DDRAM_BE       <= 8'hff;
				DDRAM_RD       <= 1'b1;
				state          <= S_VID_CMD;
			end else if (cpy_pending) begin
				cpy_pending    <= 1'b0;
				cpy_count      <= 6'd0;
				DDRAM_ADDR     <= {13'd0, cpy_src_l, 5'd0};
				DDRAM_BURSTCNT <= 8'd32;
				DDRAM_BE       <= 8'hff;
				DDRAM_RD       <= 1'b1;
				pf_kill        <= 1'b1;
				state          <= S_CPY_RD_CMD;
				if (t0_valid && t0_tag[9:0] == cpy_dst_l[10:1]) t0_valid <= 1'b0;
				if (t1_valid && t1_tag[9:0] == cpy_dst_l[10:1]) t1_valid <= 1'b0;
			end else if (cpu_go && (|cpu_rmw)) begin
				// a line on its way is waited for; a lookup made for another address takes one clock more
				if (!pf_mine && look_cpu) begin
					cpu_lane       <= cpu_addr[1:0];
					cpu_wdat_l     <= cpu_wdat;
					cpu_mask_l     <= cpu_rmwmask;
					cpu_be_l       <= cpu_rmw;
					rmw_q          <= cq[63:0];
					DDRAM_ADDR     <= {13'd0, cpu_w};
					DDRAM_BURSTCNT <= 8'd1;
					DDRAM_BE       <= 8'hff;
					DDRAM_RD       <= !look_hit;
					{pf_dn, pf_nx} <= 2'b11;
					pf_base        <= cpu_w;
					state          <= look_hit ? S_CPU_RMW_WR_CMD : S_CPU_RMW_RD_CMD;
				end
			end else if (cpu_go && cpu_rd) begin
				if (!pf_mine && look_cpu) begin
					cpu_lane       <= cpu_addr[1:0];
					{pf_dn, pf_nx} <= 2'b11;
					pf_base        <= cpu_w;
					if (look_hit) begin
						cpu_rdat <= select_word(cq[63:0], cpu_addr[1:0]);
						cpu_hold <= 1'b1;
						done_at  <= READ_EDGES - 5'd1;
					end else begin
						// the word asked for first, then the rest of its line
						rd_a           <= cpu_w;
						rd_left        <= ~cpu_w[1:0];
						rd_first       <= 1'b1;
						DDRAM_ADDR     <= {13'd0, cpu_w};
						DDRAM_BURSTCNT <= 8'd4 - {6'd0, cpu_w[1:0]};
						DDRAM_BE       <= 8'hff;
						DDRAM_RD       <= 1'b1;
						state          <= S_CPU_RD_CMD;
					end
				end
			end else if (cpu_go && (|cpu_wr)) begin
				cpu_lane       <= cpu_addr[1:0];
				cpu_wdat_l     <= cpu_wdat;
				cpu_be_l       <= cpu_wr;
				DDRAM_ADDR     <= {13'd0, cpu_w};
				DDRAM_BURSTCNT <= 8'd1;
				state          <= S_CPU_WR_CMD;
				if (pf_mine) pf_kill <= 1'b1;
				if (t0_valid && t0_tag[9:0] == cpu_addr[17:8]) t0_valid <= 1'b0;
				if (t1_valid && t1_tag[9:0] == cpu_addr[17:8]) t1_valid <= 1'b0;
			end else if (!pf_busy && (pf_dn || pf_nx)) begin
				pf_t  <= pf_dn ? pf_base + 16'd64 : {pf_base[15:2] + 1'd1, 2'b00};
				pf_dn <= 1'b0;
				if (!pf_dn) pf_nx <= 1'b0;
				state <= S_PF_LOOK;
			end
		end

		// a prefetch gives way to any other request until its command is out
		S_PF_LOOK:
			state <= (t0_miss || t1_miss || cpy_pending || (cpu_go && cpu_req)) ? S_IDLE : S_PF_DEC;

		S_PF_DEC:
			if (t0_miss || t1_miss || cpy_pending || (cpu_go && cpu_req) || look_bad || look_hit) state <= S_IDLE;
			else begin
				DDRAM_ADDR     <= {13'd0, pf_t};
				DDRAM_BURSTCNT <= 8'd4 - {6'd0, pf_t[1:0]};
				DDRAM_BE       <= 8'hff;
				DDRAM_RD       <= 1'b1;
				state          <= S_PF_CMD;
			end

		S_PF_CMD: begin
			if (!DDRAM_BUSY) begin
				DDRAM_RD <= 1'b0;
				pf_busy  <= 1'b1;
				pf_kill  <= 1'b0;
				pf_a     <= pf_t;
				state    <= S_IDLE;
			end
		end

		S_VID_CMD: begin
			if (!DDRAM_BUSY) begin
				DDRAM_RD <= 1'b0;
				state    <= S_VID_DATA;
			end
		end

		S_VID_DATA: begin
			if (main_word) begin
				fill_count <= fill_count + 1'd1;
				if (fill_count == 6'd63) begin
					if (fill_t0) t0_valid <= 1'b1;
					if (fill_t1) t1_valid <= 1'b1;
					state <= S_IDLE;
				end
			end
		end

		S_CPU_RD_CMD: begin
			if (!DDRAM_BUSY) begin
				DDRAM_RD <= 1'b0;
				state    <= S_CPU_RD_DATA;
			end
		end

		S_CPU_RD_DATA: begin
			if (main_word) begin
				if (rd_first) begin
					cpu_rdat <= select_word(DDRAM_DOUT, cpu_lane);
					cpu_done <= 1'b1;
				end
				rd_first <= 1'b0;
				rd_a     <= rd_a + 1'd1;
				rd_left  <= rd_left - 1'd1;
				if (rd_left == 2'd0) state <= S_IDLE;
			end
		end

		S_CPU_WR_CMD: begin
			if (!DDRAM_WE) begin
				DDRAM_DIN <= {4{cpu_wdat_l}};
				DDRAM_BE  <= lane_be(cpu_lane, cpu_be_l);
				DDRAM_WE  <= 1'b1;
			end else if (!DDRAM_BUSY) begin
				DDRAM_WE <= 1'b0;
				cpu_done <= 1'b1;
				state    <= S_IDLE;
			end
		end

		S_CPU_RMW_RD_CMD: begin
			if (!DDRAM_BUSY) begin
				DDRAM_RD <= 1'b0;
				state    <= S_CPU_RMW_RD_DATA;
			end
		end

		S_CPU_RMW_RD_DATA: begin
			if (main_word) begin
				rmw_q <= DDRAM_DOUT;
				state <= S_CPU_RMW_WR_CMD;
			end
		end

		S_CPU_RMW_WR_CMD: begin
			if (!DDRAM_WE) begin
				DDRAM_BURSTCNT <= 8'd1;
				DDRAM_DIN      <= {4{rmw_w}};
				DDRAM_BE       <= lane_be(cpu_lane, cpu_be_l);
				DDRAM_WE       <= 1'b1;
			end else if (!DDRAM_BUSY) begin
				DDRAM_WE <= 1'b0;
				if (req_cnt >= RMW_EDGES - 5'd1) cpu_done <= 1'b1;
				else cpu_hold <= 1'b1;
				done_at  <= RMW_EDGES - 5'd1;
				state    <= S_IDLE;
				if (t0_valid && t0_tag[9:0] == DDRAM_ADDR[15:6]) t0_valid <= 1'b0;
				if (t1_valid && t1_tag[9:0] == DDRAM_ADDR[15:6]) t1_valid <= 1'b0;
			end
		end

		S_CPY_RD_CMD: begin
			if (!DDRAM_BUSY) begin
				DDRAM_RD <= 1'b0;
				state    <= S_CPY_RD_DATA;
			end
		end

		S_CPY_RD_DATA: begin
			if (main_word) begin
				cpy_buffer[cpy_count[4:0]] <= DDRAM_DOUT;
				cpy_count <= cpy_count + 1'd1;
				if (cpy_count == 6'd31) begin
					cpy_count <= 6'd0;
					state <= S_CPY_WR_CMD;
				end
			end
		end

		S_CPY_WR_CMD: begin
			if (!DDRAM_WE) begin
				DDRAM_ADDR     <= {13'd0, cpy_dst_l, 5'd0} | {24'd0, cpy_count[4:0]};
				DDRAM_BURSTCNT <= 8'd1;
				DDRAM_DIN      <= cpy_buffer[cpy_count[4:0]];
				DDRAM_BE       <= plane_be(cpy_plane_l);
				DDRAM_WE       <= 1'b1;
			end else if (!DDRAM_BUSY) begin
				DDRAM_WE <= 1'b0;
				if (cpy_count == 6'd31) begin
					cpy_ack <= ~cpy_ack;
					state   <= S_IDLE;
				end else begin
					cpy_count <= cpy_count + 1'd1;
				end
			end
		end

		default: state <= S_RESET;
		endcase
	end
end

endmodule

`default_nettype wire
