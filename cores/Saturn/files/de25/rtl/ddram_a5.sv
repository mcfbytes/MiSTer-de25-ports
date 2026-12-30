// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  ddram_a5.sv -- the Saturn core's DDR clients on the DE25-Nano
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

// rtl/ddram.sv's part under MISTER_DE25: the same clients, addresses and handshakes, on the fabric-side LPDDR4 (DDRAM2),
// but for the CD sector ring (DDRAM). Reads overlap; the port answers in order (de25/NOTES.md, "Design")

module ddram
(
	output wire        DDRAM_CLK,
	input  wire        DDRAM_BUSY,
	output wire  [7:0] DDRAM_BURSTCNT,
	output wire [28:0] DDRAM_ADDR,
	input  wire [63:0] DDRAM_DOUT,
	input  wire        DDRAM_DOUT_READY,
	output wire        DDRAM_RD,
	output wire [63:0] DDRAM_DIN,
	output wire  [7:0] DDRAM_BE,
	output wire        DDRAM_WE,

	output wire        DDRAM2_CLK,
	input  wire        DDRAM2_BUSY,
	output wire  [7:0] DDRAM2_BURSTCNT,
	output wire [28:0] DDRAM2_ADDR,
	input  wire [63:0] DDRAM2_DOUT,
	input  wire        DDRAM2_DOUT_READY,
	output wire        DDRAM2_RD,
	output wire [63:0] DDRAM2_DIN,
	output wire  [7:0] DDRAM2_BE,
	output wire        DDRAM2_WE,

	input  wire        clk,
	input  wire        rst,
	input  wire        quiesce,        // from the clock switch: ask for nothing new (any domain)
	output reg         parked,         // no command waits, no word is on its way

	input  wire [19:2] ramh_addr,
	output wire [31:0] ramh_dout,
	input  wire [31:0] ramh_din,
	input  wire        ramh_rd,
	input  wire  [3:0] ramh_wr,
	output wire        ramh_busy,

	input  wire [18:1] cdram_addr,
	output wire [15:0] cdram_dout,
	input  wire [15:0] cdram_din,
	input  wire        cdram_rd,
	input  wire  [1:0] cdram_wr,
	output wire        cdram_busy,

	input  wire [21:1] raml_addr,
	output wire [15:0] raml_dout,
	input  wire [15:0] raml_din,
	input  wire        raml_rd,
	input  wire  [1:0] raml_wr,
	output wire        raml_busy,

	input  wire [18:1] vdp1vram_addr,
	output reg  [15:0] vdp1vram_dout,
	input  wire [15:0] vdp1vram_din,
	input  wire        vdp1vram_rd,
	input  wire  [1:0] vdp1vram_wr,
	input  wire  [8:0] vdp1vram_blen,
	output wire        vdp1vram_busy,

	input  wire [18:1] vdp1fb_addr,
	output wire [15:0] vdp1fb_dout,
	input  wire [15:0] vdp1fb_din,
	input  wire        vdp1fb_rd,
	input  wire  [1:0] vdp1fb_wr,
	output wire        vdp1fb_busy,

	input  wire [13:1] cdbuf_addr,
	output wire [15:0] cdbuf_dout,
	input  wire        cdbuf_rd,
	output wire        cdbuf_busy,

	input  wire [25:1] cart_addr,
	output wire [15:0] cart_dout,
	input  wire [15:0] cart_din,
	input  wire        cart_rd,
	input  wire  [1:0] cart_wr,
	output wire        cart_busy,

	input  wire [26:1] bios_addr,
	input  wire [15:0] bios_din,
	input  wire  [1:0] bios_wr,
	output wire        bios_busy,

	input  wire [20:1] bsram_addr,
	output wire [15:0] bsram_dout,
	input  wire [15:0] bsram_din,
	input  wire        bsram_rd,
	input  wire  [1:0] bsram_wr,
	output wire        bsram_busy
);

localparam [2:0] C_RAMH = 3'd0, C_CDRAM = 3'd1, C_RAML = 3'd2, C_VRAM = 3'd3, C_FB = 3'd4, C_CART = 3'd6, C_BSRAM = 3'd7;

reg  old_rst = 1'b0;
(* preserve, dont_merge *) reg  [1:0] q_s = 2'b11;   // each memory its own: the SDC names them
always @(posedge clk) begin old_rst <= rst; q_s <= {q_s[0], quiesce}; end
wire rst_pulse = rst & ~old_rst;

// ---- the words that come back: which read each belongs to ----
wire       rv;                         // a word for a client; the ones asked for before a reset are dropped
reg  [6:0] rb = 7'd0;                  // its number in its read
wire [2:0] rch;
wire [1:0] rsub;
wire       rlast;
wire [63:0] rd64 = DDRAM2_DOUT;

// ---- the clients ----
wire        h_wq, h_rq, h_pf, h_m;
wire [19:2] h_wa;
wire [31:0] h_wd;
wire  [3:0] h_wb;
wire [19:4] h_ra;
wire        h_wack, h_rack;
sat_ramh_cache ramh(.clk(clk), .rst(rst_pulse), .addr(ramh_addr), .din(ramh_din), .rd(ramh_rd), .wr(ramh_wr), .dout(ramh_dout),
	.busy(ramh_busy), .wq(h_wq), .wq_addr(h_wa), .wq_data(h_wd), .wq_be(h_wb), .wq_ack(h_wack), .rq(h_rq), .rq_pf(h_pf),
	.rq_addr(h_ra), .rq_m(h_m), .rq_ack(h_rack), .fill_we(rv & rch == C_RAMH), .fill_m(rsub[1]), .fill_half(rsub[0]),
	.fill_beat(rb[0]), .fill_d(rd64));

reg         ext_wr = 1'b0;             // the BIOS or backup RAM channel has written a region the line buffers may hold
wire        c_wq, c_rq, c_pf, c_w, l_wq, l_rq, l_pf, l_w, k_wq, k_rq, k_pf, k_w;
wire        c_wack, c_rack, l_wack, l_rack, k_wack, k_rack;
wire [18:1] c_wa;
wire [21:1] l_wa;
wire [25:1] k_wa;
wire [15:0] c_wd, l_wd, k_wd;
wire  [1:0] c_wb, l_wb, k_wb;
wire [18:5] c_ra;
wire [21:5] l_ra;
wire [25:5] k_ra;
sat_ddr_line #(.HI(18)) cdram(.clk(clk), .rst(rst_pulse), .flush(1'b0), .addr(cdram_addr), .din(cdram_din), .rd(cdram_rd),
	.wr(cdram_wr), .dout(cdram_dout), .busy(cdram_busy), .wq(c_wq), .wq_addr(c_wa), .wq_data(c_wd), .wq_be(c_wb), .wq_ack(c_wack),
	.rq(c_rq), .rq_pf(c_pf), .rq_line(c_ra), .rq_way(c_w), .rq_ack(c_rack), .fill_we(rv & rch == C_CDRAM), .fill_way(rsub[0]),
	.fill_beat(rb[1:0]), .fill_d(rd64));
sat_ddr_line #(.HI(21)) raml(.clk(clk), .rst(rst_pulse), .flush(ext_wr), .addr(raml_addr), .din(raml_din), .rd(raml_rd),
	.wr(raml_wr), .dout(raml_dout), .busy(raml_busy), .wq(l_wq), .wq_addr(l_wa), .wq_data(l_wd), .wq_be(l_wb), .wq_ack(l_wack),
	.rq(l_rq), .rq_pf(l_pf), .rq_line(l_ra), .rq_way(l_w), .rq_ack(l_rack), .fill_we(rv & rch == C_RAML), .fill_way(rsub[0]),
	.fill_beat(rb[1:0]), .fill_d(rd64));
sat_ddr_line #(.HI(25)) cart(.clk(clk), .rst(rst_pulse), .flush(ext_wr), .addr(cart_addr), .din(cart_din), .rd(cart_rd),
	.wr(cart_wr), .dout(cart_dout), .busy(cart_busy), .wq(k_wq), .wq_addr(k_wa), .wq_data(k_wd), .wq_be(k_wb), .wq_ack(k_wack),
	.rq(k_rq), .rq_pf(k_pf), .rq_line(k_ra), .rq_way(k_w), .rq_ack(k_rack), .fill_we(rv & rch == C_CART), .fill_way(rsub[0]),
	.fill_beat(rb[1:0]), .fill_d(rd64));

// VDP1's VRAM: upstream's buffer of up to 128 words, which VDP1 may read while the rest of its burst still comes. Two
// bursts share it, the one in use (vc) and the sprite's next line, fetched ahead; a word's place is its address.
wire        v_wq, v_full, v_wack, v_rack, v_pack;
wire [18:1] v_wa;
wire  [1:0] v_wb;
wire [15:0] v_wd;
reg         vc = 1'b0;
reg  [18:1] v_a [0:1], v_end [0:1];
reg   [8:0] v_blen [0:1];
reg   [6:0] v_base [0:1];              // the buffer's place of the burst's first word
reg   [7:0] v_cnt0 [0:1], v_cnt [0:1]; // its words in the buffer; v_cnt one clock late, as the read port is
reg   [1:0] v_ok = 2'b00, v_rq = 2'b00, v_fly = 2'b00, v_tail = 2'b00;
reg   [2:1] v_lsb = 2'd0;
reg         v_dirty = 1'b1, v_want = 1'b0, v_rold = 1'b0, v_wold = 1'b0, v_down = 1'b0, v_pf = 1'b0;
reg  [18:1] w_a = 18'd0, p_a = 18'd0;  // the request that waits for a free place; the line to fetch ahead
reg   [8:0] w_blen = 9'd0, p_blen = 9'd0;
integer j;
initial for (j = 0; j < 2; j = j + 1) begin
	v_a[j] = 18'd0; v_end[j] = 18'd0; v_blen[j] = 9'd0; v_base[j] = 7'd0; v_cnt0[j] = 8'd0; v_cnt[j] = 8'd0;
end
wire        v_redge = vdp1vram_rd & ~v_rold, v_wedge = |vdp1vram_wr & ~v_wold;
wire        v_burst = |vdp1vram_blen;
// upstream's test of a request against the buffer, then the line fetched ahead
wire        v_miss = v_dirty | (v_burst ? vdp1vram_addr != v_a[vc] :
                     |v_blen[vc] ? (vdp1vram_addr < v_a[vc] || vdp1vram_addr > v_end[vc]) : vdp1vram_addr[18:5] != v_a[vc][18:5]);
wire        v_next = v_burst & v_ok[~vc] & vdp1vram_addr == v_a[~vc] & vdp1vram_blen == v_blen[~vc];
wire        v_turn = v_redge & v_miss & v_next;
wire  [6:0] v_off  = vdp1vram_addr[9:3] - v_base[vc];
wire        v_here = {1'b0, v_off} < v_cnt[vc];
wire        v_we   = rv & rch == C_VRAM;
wire        v_id   = rsub[0];
wire        v_new  = (v_redge & v_miss & ~v_next) | v_want;
wire [18:1] n_a    = v_want ? w_a : vdp1vram_addr;
wire  [8:0] n_blen = v_want ? w_blen : vdp1vram_blen;
wire        v_t    = v_fly[~vc] ? vc : ~vc;                             // where it goes
wire        v_go   = v_new & ~v_fly[v_t] & ~v_rack & ~v_pack;
wire        v_pgo  = v_pf & ~v_new & ~v_turn & ~v_fly[~vc] & ~v_rq[~vc] & ~v_rq[vc];
wire        s_t    = v_go ? v_t : ~vc;
wire [18:1] s_a    = v_go ? n_a : p_a;
wire  [8:0] s_n    = v_go ? n_blen : p_blen;
// a sprite's lines follow each other upwards, or downwards when it is flipped
wire        s_line = (v_go & |n_blen & n_blen <= 9'd64) | (v_turn & vdp1vram_blen <= 9'd64);
wire [18:1] l_a    = v_go ? n_a : vdp1vram_addr;
wire  [8:0] l_n    = v_go ? n_blen : vdp1vram_blen;
wire        l_down = l_a == v_a[vc] - {9'd0, l_n} ? 1'b1 : l_a == v_a[vc] + {9'd0, l_n} ? 1'b0 : v_down;
always @(posedge clk) begin
	v_rold <= vdp1vram_rd;
	v_wold <= |vdp1vram_wr;
	v_tail <= {v_we & rlast & v_id, v_we & rlast & ~v_id};
	for (j = 0; j < 2; j = j + 1) begin
		v_cnt0[j] <= v_cnt0[j] + {7'd0, v_we & v_id == j[0]};
		v_cnt[j]  <= v_cnt0[j];
	end
	if (v_rack) begin v_rq[vc]  <= 1'b0; v_fly[vc]  <= 1'b1; end
	if (v_pack) begin v_rq[~vc] <= 1'b0; v_fly[~vc] <= 1'b1; end
	if (v_we & rlast) v_fly[v_id] <= 1'b0;
	if (v_redge) begin v_lsb <= vdp1vram_addr[2:1]; v_dirty <= 1'b0; end
	if (v_redge & v_miss) begin w_a <= vdp1vram_addr; w_blen <= vdp1vram_blen; end
	if (v_turn) begin vc <= ~vc; v_ok[vc] <= 1'b0; end
	if (v_new) v_want <= ~v_go;
	if (v_go) begin vc <= v_t; v_ok <= 2'b00; v_rq <= 2'b00; end
	if (v_go | v_pgo) begin
		v_ok[s_t]   <= 1'b1;
		v_rq[s_t]   <= 1'b1;
		v_a[s_t]    <= s_a;
		v_end[s_t]  <= s_a + {9'd0, s_n} - 18'd1;
		v_blen[s_t] <= s_n;
		v_base[s_t] <= |s_n ? s_a[9:3] : {s_a[9:5], 2'b00};
		v_cnt0[s_t] <= 8'd0;
		v_cnt[s_t]  <= 8'd0;
	end
	if (v_go | v_turn | v_pgo) v_pf <= s_line;
	if (s_line) begin
		v_down <= l_down;
		p_blen <= l_n;
		p_a    <= l_down ? l_a - {9'd0, l_n} : l_a + {9'd0, l_n};
	end
	if (v_wedge) begin
		if (|v_blen[vc] ? (vdp1vram_addr >= v_a[vc] && vdp1vram_addr <= v_end[vc]) : v_a[vc][18:5] == vdp1vram_addr[18:5]) v_dirty <= 1'b1;
		v_ok[~vc] <= 1'b0; v_pf <= 1'b0;
	end
	if (rst_pulse) begin
		v_dirty <= 1'b1; v_ok <= 2'b00; v_rq <= 2'b00; v_fly <= 2'b00; v_want <= 1'b0; v_pf <= 1'b0; v_blen[0] <= 9'd0; v_blen[1] <= 9'd0;
	end
end
sat_ddr_fifo #(.W(36), .L(3)) vfifo(.clk(clk), .rst(rst_pulse), .d({vdp1vram_addr, vdp1vram_wr, vdp1vram_din}), .wr(v_wedge),
	.rd(v_wack), .q({v_wa, v_wb, v_wd}), .empty(v_wq), .full(v_full));
wire [63:0] v_q;
sat_a5_sdp #(.AW(7), .BYTES(1), .BSIZE(64)) vbuf(.wclk(clk), .we(v_we), .be(1'b1), .waddr(v_base[v_id] + rb), .wdata(rd64),
	.rclk(clk), .raddr(vdp1vram_addr[9:3]), .q(v_q));
always @* case (v_lsb)
	2'd0: vdp1vram_dout = v_q[63:48];
	2'd1: vdp1vram_dout = v_q[47:32];
	2'd2: vdp1vram_dout = v_q[31:16];
	2'd3: vdp1vram_dout = v_q[15:0];
endcase
assign vdp1vram_busy = v_full | v_want | v_rq[vc] | ((v_fly[vc] | v_tail[vc]) & ~v_here);

// VDP1's framebuffer rest: upstream's one line, its writes four deep
wire        f_wq, f_full, f_wack, f_rack;
wire [18:1] f_wa;
wire  [1:0] f_wb;
wire [15:0] f_wd;
reg  [18:1] f_a = 18'd0;
reg         f_dirty = 1'b1, f_rq = 1'b0, f_fly = 1'b0, f_done = 1'b0, f_rold = 1'b0, f_wold = 1'b0;
wire        f_redge = vdp1fb_rd & ~f_rold, f_wedge = |vdp1fb_wr & ~f_wold;
wire        f_we = rv & rch == C_FB;
always @(posedge clk) begin
	f_rold <= vdp1fb_rd;
	f_wold <= |vdp1fb_wr;
	f_done <= 1'b0;
	if (f_rack) begin f_rq <= 1'b0; f_fly <= 1'b1; end
	if (f_we & rlast) begin f_fly <= 1'b0; f_done <= 1'b1; end
	if (f_redge) begin
		if (vdp1fb_addr[18:5] != f_a[18:5] || f_dirty) f_rq <= 1'b1;
		f_a <= vdp1fb_addr; f_dirty <= 1'b0;
	end
	if (f_wedge && vdp1fb_addr[18:5] == f_a[18:5]) f_dirty <= 1'b1;
	if (rst_pulse) begin f_dirty <= 1'b1; f_rq <= 1'b0; f_fly <= 1'b0; end
end
sat_ddr_fifo #(.W(36), .L(2)) ffifo(.clk(clk), .rst(rst_pulse), .d({vdp1fb_addr, vdp1fb_wr, vdp1fb_din}), .wr(f_wedge),
	.rd(f_wack), .q({f_wa, f_wb, f_wd}), .empty(f_wq), .full(f_full));
sat_ddr_buf fbuf(.clk(clk), .we(f_we), .wa(rb[1:0]), .d(rd64), .ra(f_a[4:1]), .q(vdp1fb_dout));
assign vdp1fb_busy = f_full | f_rq | f_fly | f_done;

// backup RAM for the host's save file, and the BIOS and cartridge upload
reg  [20:1] b_a = 20'd0, b_wa = 20'd0;
reg  [15:0] b_wd, o_wd;
reg   [1:0] b_wb, o_wb;
reg  [26:1] o_wa;
reg         b_rq = 1'b0, b_fly = 1'b0, b_done = 1'b0, b_wq = 1'b0, b_dirty = 1'b1, b_rold = 1'b0, b_wold = 1'b0, o_wq = 1'b0, o_wold = 1'b0;
wire        b_wack, b_rack, o_wack;
wire        b_we = rv & rch == C_BSRAM;
always @(posedge clk) begin
	b_rold <= bsram_rd;
	b_wold <= |bsram_wr;
	o_wold <= |bios_wr;
	b_done <= 1'b0;
	ext_wr <= b_wack | o_wack;
	if (b_rack) begin b_rq <= 1'b0; b_fly <= 1'b1; end
	if (b_we & rlast) begin b_fly <= 1'b0; b_done <= 1'b1; end
	if (b_wack) b_wq <= 1'b0;
	if (o_wack) o_wq <= 1'b0;
	if (bsram_rd & ~b_rold) begin
		if (bsram_addr[20:5] != b_a[20:5] || b_dirty) b_rq <= 1'b1;
		b_a <= bsram_addr; b_done <= 1'b1; b_dirty <= 1'b0;
	end
	if (|bsram_wr & ~b_wold) begin
		if (bsram_addr[20:5] == b_a[20:5]) b_dirty <= 1'b1;
		b_wa <= bsram_addr; b_wd <= bsram_din; b_wb <= bsram_wr; b_wq <= 1'b1;
	end
	if (|bios_wr & ~o_wold) begin o_wa <= bios_addr; o_wd <= bios_din; o_wb <= bios_wr; o_wq <= 1'b1; end
	if (rst_pulse) begin b_rq <= 1'b0; b_fly <= 1'b0; b_wq <= 1'b0; o_wq <= 1'b0; b_dirty <= 1'b1; end
end
sat_ddr_buf bbuf(.clk(clk), .we(b_we), .wa(rb[1:0]), .d(rd64), .ra(b_a[4:1]), .q(bsram_dout));
assign bsram_busy = b_wq | b_rq | b_fly | b_done;
assign bios_busy  = o_wq;

// ---- the next command: upstream's order, each client's writes before its reads, then what is fetched ahead ----
reg         c_rd = 1'b0, c_we = 1'b0;
reg  [26:3] c_ad = 24'd0;
reg  [63:0] c_di = 64'd0;
reg   [7:0] c_be = 8'd0, c_bl = 8'd1;
wire        load = ~(c_rd | c_we) | ~DDRAM2_BUSY;
wire        q_full;
localparam N = 19;
wire [N-1:0] want = {
	k_rq & k_pf, c_rq & c_pf, l_rq & l_pf, h_rq & h_pf, v_rq[~vc],   // 18..14 ahead
	o_wq, b_rq, b_wq, k_rq & ~k_pf, k_wq, f_rq, ~f_wq,           // 13..7
	v_rq[vc], ~v_wq, l_rq & ~l_pf, l_wq, c_rq & ~c_pf, c_wq,         // 6..1 (cdram write lowest)
	1'b0 };
// RAM-H goes first of all: its writes, then a line it waits for
wire        go  = load & ~q_s[1] & ~rst_pulse;
wire        ghw = go & h_wq;
wire        ghr = go & ~h_wq & h_rq & ~h_pf & ~q_full;
wire        gen = go & ~h_wq & ~(h_rq & ~h_pf);
// a client's own write goes before its read, and a read needs a place in the queue
wire [N-1:0] rdy;
assign rdy[0]  = 1'b0;
assign rdy[1]  = want[1];
assign rdy[2]  = want[2]  & ~want[1] & ~q_full;
assign rdy[3]  = want[3];
assign rdy[4]  = want[4]  & ~want[3] & ~q_full;
assign rdy[5]  = want[5];
assign rdy[6]  = want[6]  & ~want[5] & ~q_full;
assign rdy[7]  = want[7];
assign rdy[8]  = want[8]  & ~want[7] & ~q_full;
assign rdy[9]  = want[9];
assign rdy[10] = want[10] & ~want[9] & ~q_full;
assign rdy[11] = want[11];
assign rdy[12] = want[12] & ~want[11] & ~q_full;
assign rdy[13] = want[13];
assign rdy[14] = want[14] & ~want[5] & ~q_full;
assign rdy[15] = want[15] & ~q_full;
assign rdy[16] = want[16] & ~want[3] & ~q_full;
assign rdy[17] = want[17] & ~want[1] & ~q_full;
assign rdy[18] = want[18] & ~want[9] & ~q_full;
wire [N-1:0] g = rdy & (~rdy + {{(N-1){1'b0}}, 1'b1}) & {N{gen}};
assign h_wack = ghw;
assign h_rack = ghr | g[15];
assign c_wack = g[1];
assign c_rack = g[2] | g[17];
assign l_wack = g[3];
assign l_rack = g[4] | g[16];
assign v_wack = g[5];
assign v_rack = g[6];
assign v_pack = g[14];
wire        v_i = v_pack ? ~vc : vc;
assign f_wack = g[7];
assign f_rack = g[8];
assign k_wack = g[9];
assign k_rack = g[10] | g[18];
assign b_wack = g[11];
assign b_rack = g[12];
assign o_wack = g[13];

// upstream's address map (rtl/ddram.sv), a 32-byte line or one 64-bit word
wire [26:3] a_bs_w = b_wa[20] ? {7'b1000000, b_wa[19:3]}      : {11'b00000010000, b_wa[15:3]};
wire [26:3] a_bs_r = b_a[20]  ? {7'b1000000, b_a[19:5], 2'd0} : {11'b00000010000, b_a[15:5], 2'd0};
wire [26:3] a_v_r  = |v_blen[v_i] ? {8'b00001000, v_a[v_i][18:3]} : {8'b00001000, v_a[v_i][18:5], 2'd0};
wire  [9:0] v_len  = {1'b0, v_blen[v_i]} + {8'd0, v_a[v_i][2:1]} + 10'd3;           // from the word's place in its 64 bits
wire  [7:0] n_v_r  = |v_blen[v_i] ? v_len[9:2] : 8'd4;
wire [26:3] n_ad =
	({24{h_wack}} & {7'b0000011, h_wa[19:3]}) | ({24{h_rack}} & {7'b0000011, h_ra, 1'b0}) |
	({24{c_wack}} & {8'b00010000, c_wa[18:3]}) | ({24{c_rack}} & {8'b00010000, c_ra, 2'd0}) |
	({24{l_wack}} & {5'b00000, l_wa[21:3]}) | ({24{l_rack}} & {5'b00000, l_ra, 2'd0}) |
	({24{v_wack}} & {8'b00001000, v_wa[18:3]}) | ({24{v_rack | v_pack}} & a_v_r) |
	({24{f_wack}} & {8'b00001001, f_wa[18:3]}) | ({24{f_rack}} & {8'b00001001, f_a[18:5], 2'd0}) |
	({24{k_wack}} & {1'b1, k_wa[25:3]}) | ({24{k_rack}} & {1'b1, k_ra, 2'd0}) |
	({24{b_wack}} & a_bs_w) | ({24{b_rack}} & a_bs_r) | ({24{o_wack}} & o_wa[26:3]);
wire [15:0] n_d16 = ({16{c_wack}} & c_wd) | ({16{l_wack}} & l_wd) | ({16{v_wack}} & v_wd) | ({16{f_wack}} & f_wd) |
	({16{k_wack}} & k_wd) | ({16{b_wack}} & b_wd) | ({16{o_wack}} & o_wd);
wire  [1:0] n_b16 = ({2{c_wack}} & c_wb) | ({2{l_wack}} & l_wb) | ({2{v_wack}} & v_wb) | ({2{f_wack}} & f_wb) |
	({2{k_wack}} & k_wb) | ({2{b_wack}} & b_wb) | ({2{o_wack}} & o_wb);
wire  [1:0] n_ln  = ({2{c_wack}} & c_wa[2:1]) | ({2{l_wack}} & l_wa[2:1]) | ({2{v_wack}} & v_wa[2:1]) | ({2{f_wack}} & f_wa[2:1]) |
	({2{k_wack}} & k_wa[2:1]) | ({2{b_wack}} & b_wa[2:1]) | ({2{o_wack}} & o_wa[2:1]);
wire        n_wr  = h_wack | c_wack | l_wack | v_wack | f_wack | k_wack | b_wack | o_wack;
wire        n_rd  = h_rack | c_rack | l_rack | v_rack | v_pack | f_rack | k_rack | b_rack;
wire  [2:0] n_ch  = h_rack ? C_RAMH : c_rack ? C_CDRAM : l_rack ? C_RAML : (v_rack | v_pack) ? C_VRAM : f_rack ? C_FB : k_rack ? C_CART : C_BSRAM;
wire  [1:0] n_sub = h_rack ? {h_m, h_ra[4]} : {1'b0, c_rack ? c_w : l_rack ? l_w : k_rack ? k_w : v_i};
wire  [7:0] n_bl  = h_rack ? 8'd2 : (v_rack | v_pack) ? n_v_r : 8'd4;
always @(posedge clk) if (load) begin
	c_we <= n_wr;
	c_rd <= n_rd;
	c_ad <= n_ad;
	c_bl <= n_rd ? n_bl : 8'd1;
	c_di <= h_wack ? {2{h_wd}} : {4{n_d16}};
	c_be <= h_wack ? (h_wa[2] ? {4'd0, h_wb} : {h_wb, 4'd0}) : n_wr ? {n_b16, 6'd0} >> {n_ln, 1'b0} : 8'hFF;
end
assign DDRAM2_CLK      = clk;
assign DDRAM2_RD       = c_rd;
assign DDRAM2_WE       = c_we;
assign DDRAM2_ADDR     = {5'd0, c_ad};
assign DDRAM2_BURSTCNT = c_bl;
assign DDRAM2_DIN      = c_di;
assign DDRAM2_BE       = c_be;

// ---- the reads on their way, in order: client, part, words ----
(* ramstyle = "MLAB, no_rw_check" *) reg [12:0] o_mem [0:15];
integer i;
initial for (i = 0; i < 16; i = i + 1) o_mem[i] = 13'd0;
reg  [3:0] o_wp = 4'd0, o_rp = 4'd0;
reg  [4:0] o_n = 5'd0, o_drop = 5'd0;
wire [12:0] o_q = o_mem[o_rp];
wire       o_end = DDRAM2_DOUT_READY & {1'b0, rb} == o_q[7:0] - 8'd1;
assign q_full = o_n[4];
assign rch    = o_q[12:10];
assign rsub   = o_q[9:8];
assign rlast  = o_end;
assign rv     = DDRAM2_DOUT_READY & o_drop == 5'd0 & ~rst_pulse;
always @(posedge clk) begin
	if (n_rd) begin o_mem[o_wp] <= {n_ch, n_sub, n_bl}; o_wp <= o_wp + 4'd1; end
	if (DDRAM2_DOUT_READY) rb <= o_end ? 7'd0 : rb + 7'd1;
	if (o_end) o_rp <= o_rp + 4'd1;
	o_n <= o_n + {4'd0, n_rd} - {4'd0, o_end};
	if (rst_pulse)              o_drop <= o_n - {4'd0, o_end};
	else if (|o_drop & o_end)   o_drop <= o_drop - 5'd1;
end

// ---- the CD sector ring in the HPS's memory: upstream's one line ----
reg  [13:1] r_a = 13'd0;
reg         r_dirty = 1'b1, r_rq = 1'b0, r_fly = 1'b0, r_done = 1'b0, r_old = 1'b0;
reg         r_need = 1'b0;
reg   [1:0] r_b = 2'd0;
wire        r_last = DDRAM_DOUT_READY & (&r_b);
always @(posedge clk) begin
	r_old  <= cdbuf_rd;
	r_done <= 1'b0;
	if (r_rq & ~DDRAM_BUSY) begin r_rq <= 1'b0; r_fly <= 1'b1; end
	if (DDRAM_DOUT_READY) r_b <= r_b + 2'd1;
	if (r_last) begin r_fly <= 1'b0; r_done <= 1'b1; r_need <= 1'b0; end
	if (cdbuf_rd & ~r_old) begin
		if (cdbuf_addr[13:5] != r_a[13:5] || r_dirty) begin r_need <= 1'b1; r_rq <= 1'b1; end
		r_a <= cdbuf_addr; r_done <= 1'b1; r_dirty <= 1'b0;
	end
	if (rst_pulse) r_dirty <= 1'b1;
end
assign DDRAM_CLK      = clk;
assign DDRAM_RD       = r_rq;
assign DDRAM_WE       = 1'b0;
assign DDRAM_ADDR     = {5'b00110, 13'b0010000000000, r_a[13:5], 2'd0};
assign DDRAM_BURSTCNT = 8'd4;
assign DDRAM_DIN      = 64'd0;
assign DDRAM_BE       = 8'hFF;
sat_ddr_buf rbuf(.clk(clk), .we(DDRAM_DOUT_READY), .wa(r_b), .d(DDRAM_DOUT), .ra(r_a[4:1]), .q(cdbuf_dout));
assign cdbuf_busy = r_need | r_done;

// ---- the clock switch ----
reg [5:0] still = 6'd0;
always @(posedge clk) begin
	still  <= (q_s[1] & ~c_rd & ~c_we & o_n == 5'd0 & ~r_rq & ~r_fly) ? still + {5'd0, ~&still} : 6'd0;
	parked <= &still;
end
initial parked = 1'b0;

endmodule


// A client with a line of 32 bytes in rtl/ddram.sv: here two, so that the next one can be fetched ahead, and a half
// line is given as soon as it is whole. busy rises on the clock after rd or wr, as upstream's.
module sat_ddr_line #(parameter HI = 21)
(
	input  wire         clk,
	input  wire         rst,
	input  wire         flush,

	input  wire  [HI:1] addr,
	input  wire  [15:0] din,
	input  wire         rd,
	input  wire   [1:0] wr,
	output reg   [15:0] dout,
	output wire         busy,

	output reg          wq,
	output reg   [HI:1] wq_addr,
	output reg   [15:0] wq_data,
	output reg    [1:0] wq_be,
	input  wire         wq_ack,

	output wire         rq,
	output wire         rq_pf,
	output wire  [HI:5] rq_line,
	output wire         rq_way,
	input  wire         rq_ack,

	input  wire         fill_we,
	input  wire         fill_way,
	input  wire   [1:0] fill_beat,
	input  wire  [63:0] fill_d
);

reg          rd_old = 1'b0, wr_old = 1'b0;
reg   [HI:1] ra = 0;
reg   [HI:5] t [0:1];
reg    [1:0] v = 2'b00, bad = 2'b00, fly = 2'b00, ask = 2'b00, ahead = 2'b00, h0 = 2'b00;   // h0: the first half is in
reg          cur = 1'b0, need = 1'b0, wchk = 1'b0, pchk = 1'b0;
integer i;
initial begin wq = 1'b0; wq_addr = 0; for (i = 0; i < 2; i = i + 1) t[i] = 0; end

// one comparison a clock: a write's line, the line read, or the line after it
wire  [HI:5] nxt = ra[HI:5] + 1'd1;
wire  [HI:5] cl  = wchk ? wq_addr[HI:5] : (need | ~pchk) ? ra[HI:5] : nxt;
wire   [1:0] m   = {v[1] & ~bad[1] & t[1] == cl, v[0] & ~bad[0] & t[0] == cl};
wire         w   = m[1];
wire         ok  = |m & (~fly[w] | (h0[w] & ~ra[4]));
wire         vw  = fly[~cur] ? cur : ~cur;               // the way to give up: the one not in use, unless it is on its way
wire         al  = need & ~wchk & ~|m & ~fly[vw];
wire         pal = pchk & ~need & ~wchk & ~|m & ~fly[~cur];
assign busy = wq | need;

wire pick = (ask[0] & ~ahead[0]) ? 1'b0 : (ask[1] & ~ahead[1]) ? 1'b1 : ~ask[0];
assign rq      = |ask;
assign rq_pf   = ahead[pick];
assign rq_line = t[pick];
assign rq_way  = pick;

always @(posedge clk) begin
	rd_old <= rd;
	wr_old <= |wr;
	wchk   <= 1'b0;
	if (wq_ack) wq <= 1'b0;
	if (rq_ack) ask[pick] <= 1'b0;
	if (fill_we & fill_beat == 2'd1) h0[fill_way] <= 1'b1;
	if (fill_we & fill_beat == 2'd3) fly[fill_way] <= 1'b0;
	if (wchk) bad <= bad | m;
	if (need & ~wchk) begin
		if (ok) begin need <= 1'b0; cur <= w; pchk <= 1'b1; end
		if (|m) ahead[w] <= 1'b0;
	end
	else if (pchk & ~wchk & (|m | ~fly[~cur])) pchk <= 1'b0;
	if (al | pal) begin
		t[al ? vw : ~cur]     <= cl;
		v[al ? vw : ~cur]     <= 1'b1;
		bad[al ? vw : ~cur]   <= 1'b0;
		fly[al ? vw : ~cur]   <= 1'b1;
		ask[al ? vw : ~cur]   <= 1'b1;
		h0[al ? vw : ~cur]    <= 1'b0;
		ahead[al ? vw : ~cur] <= pal;
		if (al) cur <= vw;
	end
	if (rd & ~rd_old) begin ra <= addr; need <= 1'b1; pchk <= 1'b0; end
	if (|wr & ~wr_old) begin wq <= 1'b1; wq_addr <= addr; wq_data <= din; wq_be <= wr; wchk <= 1'b1; end
	if (flush) bad <= 2'b11;
	if (rst) begin wq <= 1'b0; need <= 1'b0; pchk <= 1'b0; wchk <= 1'b0; v <= 2'b00; fly <= 2'b00; ask <= 2'b00; end
end

(* ramstyle = "MLAB, no_rw_check" *) reg [63:0] l_mem [0:7];
initial for (i = 0; i < 8; i = i + 1) l_mem[i] = 64'd0;
always @(posedge clk) if (fill_we) l_mem[{fill_way, fill_beat}] <= fill_d;
wire [63:0] q = l_mem[{need ? w : cur, ra[4:3]}];
always @* case (ra[2:1])
	2'd0: dout = q[63:48];
	2'd1: dout = q[47:32];
	2'd2: dout = q[31:16];
	2'd3: dout = q[15:0];
endcase

endmodule


// one line of four 64-bit words, read by the 16-bit word
module sat_ddr_buf
(
	input  wire        clk,
	input  wire        we,
	input  wire  [1:0] wa,
	input  wire [63:0] d,
	input  wire  [4:1] ra,
	output reg  [15:0] q
);

(* ramstyle = "MLAB, no_rw_check" *) reg [63:0] b_mem [0:3];
integer i;
initial for (i = 0; i < 4; i = i + 1) b_mem[i] = 64'd0;
always @(posedge clk) if (we) b_mem[wa] <= d;
wire [63:0] w = b_mem[ra[4:3]];
always @* case (ra[2:1])
	2'd0: q = w[63:48];
	2'd1: q = w[47:32];
	2'd2: q = w[31:16];
	2'd3: q = w[15:0];
endcase

endmodule

`default_nettype wire
