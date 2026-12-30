// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  ddram_ds_a5.sv -- the Saturn core's DDR clients on the SDRAM module (the dual-SDRAM revision)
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

// rtl/ddram.sv's part in the dual-SDRAM build under MISTER_DE25: its clients and handshakes, on the two banks of the module
// that work RAM-H leaves (sdram2_a5.sv), but for the CD sector ring, which Main writes into DDRAM (de25/NOTES.md)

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

	input  wire  [1:0] lo_free,        // sdram2_a5.sv's port
	output wire        lo_want,
	output wire        lo_go,
	output wire        lo_we,
	output wire [23:1] lo_a,
	output wire  [1:0] lo_n,
	output wire [15:0] lo_d,
	output wire  [1:0] lo_be,
	output wire  [4:0] lo_tag,
	input  wire        lo_v,
	input  wire  [4:0] lo_vtag,
	input  wire  [1:0] lo_vp,
	input  wire        lo_vlast,
	input  wire [31:0] lo_q,

	input  wire        clk,
	input  wire        rst,
	input  wire        quiesce,        // from the clock switch: ask for nothing new (any domain)
	output reg         parked,

	input  wire [19:2] ramh_addr,      // work RAM-H is sdram2_a5.sv's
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

assign ramh_dout = 32'd0;
assign ramh_busy = 1'b0;

reg  old_rst = 1'b0;
(* preserve, dont_merge *) reg  [1:0] q_s = 2'b11;   // each memory its own: the SDC names them
always @(posedge clk) begin old_rst <= rst; q_s <= {q_s[0], quiesce}; end
wire rst_pulse = rst & ~old_rst;

// ---- the clients: 0 RAM-L, 1 CD RAM, 2 cartridge, 3 VDP1's VRAM, 4 its framebuffers' rest, 5 backup RAM for the host.
// Each asks for one thing at a time; the lowest number whose bank is free goes. A tag is {client, generation}
localparam N = 7;                      // 6 is the upload, writes only
wire [N-1:0] q_go, q_we, ack;
wire  [23:1] q_a [0:N-1];
wire   [1:0] q_n [0:N-1], q_be [0:N-1], q_g [0:N-1];
wire  [15:0] q_d [0:N-1];
wire [N-1:0] rdy, pick;
genvar i;
generate for (i = 0; i < N; i = i + 1) begin : gr
	assign rdy[i] = q_go[i] & lo_free[q_a[i][4]];
end endgenerate
assign pick = rdy & (~rdy + {{(N-1){1'b0}}, 1'b1});
assign ack  = pick & {N{~q_s[1] & ~rst_pulse}};
assign lo_want = |q_go;
assign lo_go   = |ack;
reg   [2:0] sel;
always @* begin
	sel = 3'd0;
	if (pick[1]) sel = 3'd1;
	if (pick[2]) sel = 3'd2;
	if (pick[3]) sel = 3'd3;
	if (pick[4]) sel = 3'd4;
	if (pick[5]) sel = 3'd5;
	if (pick[6]) sel = 3'd6;
end
assign lo_we  = q_we[sel];
assign lo_a   = q_a[sel];
assign lo_n   = q_n[sel];
assign lo_d   = q_d[sel];
assign lo_be  = q_be[sel];
assign lo_tag = {sel, q_g[sel]};

// upstream's 64 MB map (byte offsets) in the module's 16 MB: 0 BIOS, backup RAM and RAM-L as they are, 0x180000 CD RAM,
// 0x300000 VDP1's VRAM, 0x380000 its framebuffers' rest, 0x800000 the cartridge, of which the machine uses 8 MB at most
reg  ext_wr = 1'b0;                    // the BIOS or backup RAM channel has written a region a line may hold
wire [18:1] c_a;
wire [21:1] l_a;
wire [25:1] k_a;
sat_ds_line #(.HI(21), .ID(3'd0)) raml(.clk(clk), .rst(rst_pulse), .flush(ext_wr), .addr(raml_addr), .din(raml_din), .rd(raml_rd),
	.wr(raml_wr), .dout(raml_dout), .busy(raml_busy), .q_go(q_go[0]), .q_we(q_we[0]), .q_a(l_a), .q_n(q_n[0]), .q_d(q_d[0]),
	.q_be(q_be[0]), .q_g(q_g[0]), .q_ack(ack[0]), .v(lo_v), .vtag(lo_vtag), .vp(lo_vp), .vlast(lo_vlast), .vd(lo_q));
sat_ds_line #(.HI(18), .ID(3'd1)) cdram(.clk(clk), .rst(rst_pulse), .flush(1'b0), .addr(cdram_addr), .din(cdram_din), .rd(cdram_rd),
	.wr(cdram_wr), .dout(cdram_dout), .busy(cdram_busy), .q_go(q_go[1]), .q_we(q_we[1]), .q_a(c_a), .q_n(q_n[1]), .q_d(q_d[1]),
	.q_be(q_be[1]), .q_g(q_g[1]), .q_ack(ack[1]), .v(lo_v), .vtag(lo_vtag), .vp(lo_vp), .vlast(lo_vlast), .vd(lo_q));
sat_ds_line #(.HI(25), .ID(3'd2)) cart(.clk(clk), .rst(rst_pulse), .flush(ext_wr), .addr(cart_addr), .din(cart_din), .rd(cart_rd),
	.wr(cart_wr), .dout(cart_dout), .busy(cart_busy), .q_go(q_go[2]), .q_we(q_we[2]), .q_a(k_a), .q_n(q_n[2]), .q_d(q_d[2]),
	.q_be(q_be[2]), .q_g(q_g[2]), .q_ack(ack[2]), .v(lo_v), .vtag(lo_vtag), .vp(lo_vp), .vlast(lo_vlast), .vd(lo_q));
assign q_a[0] = {2'b00, l_a};
assign q_a[1] = {5'b00011, c_a};
assign q_a[2] = {1'b1, k_a[22:1]};

// VDP1's VRAM: upstream's buffer of up to 128 words, which VDP1 may read while the rest of its burst still comes. A
// request off a burst's order is a line of 32 bytes, the word asked for first, as upstream's is. A flipped sprite reads its
// line from the end: once it does, the rest of the burst is asked for from the end down
reg  [18:1] v_a = 18'd0, v_end = 18'd0;
reg   [8:0] v_blen = 9'd0;
reg   [9:2] v_base = 8'd0;             // the buffer's place of the burst's first longword
reg   [7:0] v_cnt0 = 8'd0, v_cnt = 8'd0;   // the burst's longwords in the buffer; v_cnt one clock late, as the read port is
reg   [7:0] v_in0 = 8'd0, v_in = 8'd0;     // a line's longwords in the buffer, the same
reg  [18:2] v_nx = 17'd0;              // the next longword to ask for
reg   [7:0] v_left = 8'd0;             // and how many
reg   [9:4] v_hi = 6'd0;               // where the longwords that come belong
reg         v_dn = 1'b0;               // from the end down:
reg   [7:0] v_iss = 8'd0;              // the longwords asked for upwards before,
reg  [18:4] v_dp = 15'd0;              // the next 16 bytes to ask for,
reg   [9:4] v_hid = 6'd0;              // where they belong, their last longword first,
reg         v_mid = 1'b0;
reg   [7:0] v_dlo0 = 8'hFF, v_dlo = 8'hFF;   // and the least that is in, counted from the first
reg   [7:0] v_tot = 8'd0;              // the burst's longwords
reg   [1:0] v_g = 2'd0;
reg   [2:1] v_lsb = 2'd0;
reg         v_dirty = 1'b1, v_fly = 1'b0, v_rold = 1'b0, v_wold = 1'b0;
wire        v_redge = vdp1vram_rd & ~v_rold, v_wedge = |vdp1vram_wr & ~v_wold;
wire        v_burst = |v_blen;
wire        v_miss = v_dirty | (|vdp1vram_blen ? vdp1vram_addr != v_a : v_burst ? (vdp1vram_addr < v_a || vdp1vram_addr > v_end) :
                     vdp1vram_addr[18:5] != v_a[18:5]);
wire  [9:2] v_off  = vdp1vram_addr[9:2] - v_base;
wire        v_here = v_burst ? v_off < v_cnt || v_off >= v_dlo : v_in[vdp1vram_addr[4:2]];
wire        v_wv   = lo_v & lo_vtag == {3'd3, v_g};
wire        v_dph  = v_dn & v_cnt0 == v_iss;
wire  [9:2] v_wa   = {v_dph ? v_hid : v_hi, lo_vp};
wire        v_empty, v_full;
wire [18:1] vw_a;
wire  [1:0] vw_be;
wire [15:0] vw_d;
wire  [9:0] v_len  = {1'b0, vdp1vram_blen} + {9'd0, vdp1vram_addr[1]} + 10'd1;
wire [18:1] v_last = vdp1vram_addr + {9'd0, vdp1vram_blen} - 18'd1;
wire  [1:0] v_pn   = ~v_nx[3:2];       // longwords to the end of its 16 bytes, less one
wire        v_most = v_left <= (v_burst ? {6'd0, v_pn} + 8'd1 : 8'd4);
wire        v_rack = ack[3] & v_empty;
wire        v_flip = v_redge & ~v_miss & v_burst & ~v_dn & |v_left & |v_iss & vdp1vram_addr[18:4] == v_end[18:4] & v_nx[18:4] != v_end[18:4];
wire  [9:2] v_dst  = {v_hid, 2'b00} - v_base;
always @(posedge clk) begin
	v_rold <= vdp1vram_rd;
	v_wold <= |vdp1vram_wr;
	v_cnt  <= v_cnt0;
	v_in   <= v_in0;
	v_dlo  <= v_dlo0;
	if (v_wv & v_dph) begin
		v_mid <= ~lo_vlast;
		if (~v_mid) v_dlo0 <= v_dst + {6'd0, lo_vp};
		if (lo_vlast) begin
			v_hid <= v_hid - 6'd1; v_dlo0 <= v_dst;
			if (v_hid == v_nx[9:4]) v_fly <= 1'b0;
		end
	end
	if (v_wv & ~v_dph) begin
		v_cnt0 <= v_cnt0 + 8'd1;
		v_in0[v_wa[4:2]] <= 1'b1;
		if (lo_vlast) v_hi <= v_burst ? v_hi + 6'd1 : v_hi ^ 6'd1;
		if (v_burst ? v_cnt0 + 8'd1 == v_tot : &(v_in0 | (8'd1 << v_wa[4:2]))) v_fly <= 1'b0;
	end
	if (v_flip) v_dn <= 1'b1;
	if (v_rack & v_dn) begin
		v_dp <= v_dp - 15'd1;
		if (v_dp == v_nx[18:4]) v_left <= 8'd0;
	end
	if (v_rack & ~v_dn) begin
		v_iss  <= v_iss + {6'd0, q_n[3]} + 8'd1;
		v_left <= v_most ? 8'd0 : v_left - (v_burst ? {6'd0, v_pn} + 8'd1 : 8'd4);
		v_nx   <= v_burst ? {v_nx[18:4] + 15'd1, 2'b00} : {v_nx[18:5], ~v_nx[4], v_nx[3:2]};
	end
	if (v_redge) begin v_lsb <= vdp1vram_addr[2:1]; v_dirty <= 1'b0; end
	if (v_redge & v_miss) begin
		v_a    <= vdp1vram_addr;
		v_end  <= v_last;
		v_blen <= vdp1vram_blen;
		v_base <= vdp1vram_addr[9:2];
		v_nx   <= vdp1vram_addr[18:2];
		v_left <= |vdp1vram_blen ? v_len[8:1] : 8'd8;
		v_tot  <= v_len[8:1];
		v_hi   <= vdp1vram_addr[9:4];
		v_dn   <= 1'b0; v_mid <= 1'b0; v_iss <= 8'd0; v_dlo0 <= 8'hFF; v_dlo <= 8'hFF;
		v_dp   <= v_last[18:4]; v_hid <= v_last[9:4];
		v_g    <= v_g + 2'd1;
		v_fly  <= 1'b1;
		v_cnt0 <= 8'd0; v_cnt <= 8'd0; v_in0 <= 8'd0; v_in <= 8'd0;
	end
	if (v_wedge && (v_burst ? (vdp1vram_addr >= v_a && vdp1vram_addr <= v_end) : v_a[18:5] == vdp1vram_addr[18:5])) v_dirty <= 1'b1;
	if (rst_pulse) begin v_dirty <= 1'b1; v_fly <= 1'b0; v_left <= 8'd0; v_blen <= 9'd0; v_g <= v_g + 2'd1; end
end
sat_ddr_fifo #(.W(36), .L(3)) vfifo(.clk(clk), .rst(rst_pulse), .d({vdp1vram_addr, vdp1vram_wr, vdp1vram_din}), .wr(v_wedge),
	.rd(ack[3] & ~v_empty), .q({vw_a, vw_be, vw_d}), .empty(v_empty), .full(v_full));
wire [31:0] v_q;
sat_a5_sdp #(.AW(8), .BYTES(1), .BSIZE(32)) vbuf(.wclk(clk), .we(v_wv), .be(1'b1), .waddr(v_wa), .wdata(lo_q),
	.rclk(clk), .raddr(vdp1vram_addr[9:2]), .q(v_q));
always @* vdp1vram_dout = v_lsb[1] ? v_q[15:0] : v_q[31:16];
assign vdp1vram_busy = v_full | (v_fly & ~v_here);
assign q_go[3] = ~v_empty | |v_left;
assign q_we[3] = ~v_empty;
assign q_a[3]  = {5'b00110, ~v_empty ? vw_a : v_dn ? {v_dp, v_dp == v_end[18:4] ? v_end[3:2] : 2'd3, 1'b0} : {v_nx, 1'b0}};
assign q_n[3]  = v_dn ? 2'd3 : v_burst & v_most ? v_left[1:0] - 2'd1 : v_burst ? v_pn : 2'd3;
assign q_d[3]  = vw_d;
assign q_be[3] = vw_be;
assign q_g[3]  = v_g;

// VDP1's framebuffer rest: one line, its writes four deep
wire        f_empty, f_full, f_rgo, f_rwe, fr_busy;
wire [18:1] fw_a, fr_a;
wire [15:0] fw_d, fr_d;
wire  [1:0] fw_be, fr_be, fr_n;
reg         f_wold = 1'b0;
reg  [18:5] f_la = 14'd0;
wire        f_wedge = |vdp1fb_wr & ~f_wold;
always @(posedge clk) begin f_wold <= |vdp1fb_wr; if (vdp1fb_rd) f_la <= vdp1fb_addr[18:5]; end
sat_ddr_fifo #(.W(36), .L(2)) ffifo(.clk(clk), .rst(rst_pulse), .d({vdp1fb_addr, vdp1fb_wr, vdp1fb_din}), .wr(f_wedge),
	.rd(ack[4] & ~f_empty), .q({fw_a, fw_be, fw_d}), .empty(f_empty), .full(f_full));
sat_ds_line #(.HI(18), .ID(3'd4)) fbline(.clk(clk), .rst(rst_pulse), .flush(f_wedge && vdp1fb_addr[18:5] == f_la), .addr(vdp1fb_addr),
	.din(16'd0), .rd(vdp1fb_rd), .wr(2'b00), .dout(vdp1fb_dout), .busy(fr_busy), .q_go(f_rgo), .q_we(f_rwe), .q_a(fr_a), .q_n(fr_n),
	.q_d(fr_d), .q_be(fr_be), .q_g(q_g[4]), .q_ack(ack[4] & f_empty), .v(lo_v), .vtag(lo_vtag), .vp(lo_vp), .vlast(lo_vlast), .vd(lo_q));
assign vdp1fb_busy = f_full | fr_busy;
assign q_go[4] = ~f_empty | f_rgo;
assign q_we[4] = ~f_empty;
assign q_a[4]  = {5'b00111, f_empty ? fr_a : fw_a};
assign q_n[4]  = fr_n;
assign q_d[4]  = fw_d;
assign q_be[4] = fw_be;

// backup RAM for the host's save file: upstream's two regions, the console's and the cartridge's
wire [20:1] b_a;
sat_ds_line #(.HI(20), .ID(3'd5)) bsram(.clk(clk), .rst(rst_pulse), .flush(1'b0), .addr(bsram_addr), .din(bsram_din), .rd(bsram_rd),
	.wr(bsram_wr), .dout(bsram_dout), .busy(bsram_busy), .q_go(q_go[5]), .q_we(q_we[5]), .q_a(b_a), .q_n(q_n[5]), .q_d(q_d[5]),
	.q_be(q_be[5]), .q_g(q_g[5]), .q_ack(ack[5]), .v(lo_v), .vtag(lo_vtag), .vp(lo_vp), .vlast(lo_vlast), .vd(lo_q));
assign q_a[5] = b_a[20] ? {4'b1000, b_a[19:1]} : {8'b00010000, b_a[15:1]};

// the BIOS and the cartridge as Main sends them; what lies past the cartridge's 8 MB is taken and dropped
reg  [26:1] o_a = 26'd0;
reg  [15:0] o_d = 16'd0;
reg   [1:0] o_be = 2'd0;
reg         o_q = 1'b0, o_old = 1'b0;
wire        o_far = o_a[26] & |o_a[25:23];
always @(posedge clk) begin
	o_old  <= |bios_wr;
	ext_wr <= ack[6] | (ack[5] & q_we[5]);
	if (ack[6] | o_far) o_q <= 1'b0;
	if (|bios_wr & ~o_old) begin o_a <= bios_addr; o_d <= bios_din; o_be <= bios_wr; o_q <= 1'b1; end
	if (rst_pulse) o_q <= 1'b0;
end
assign bios_busy = o_q;
assign q_go[6] = o_q & ~o_far;
assign q_we[6] = 1'b1;
assign q_a[6]  = o_a[26] ? {1'b1, o_a[22:1]} : {2'b00, o_a[21:1]};
assign q_n[6]  = 2'd0;
assign q_d[6]  = o_d;
assign q_be[6] = o_be;
assign q_g[6]  = 2'd0;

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

// ---- the clock switch: the module's side is sdram2_a5.sv's ----
reg [5:0] still = 6'd0;
initial parked = 1'b0;
always @(posedge clk) begin
	still  <= (q_s[1] & ~r_rq & ~r_fly) ? still + {5'd0, ~&still} : 6'd0;
	parked <= &still;
end

endmodule


// A client with a line of 32 bytes in rtl/ddram.sv. The line is two reads of 16 bytes, one a bank, the longword asked for
// first, and each longword is given as soon as it is in. busy rises on the clock after rd or wr, as upstream's.
module sat_ds_line #(parameter HI = 21, parameter [2:0] ID = 3'd0)
(
	input  wire         clk,
	input  wire         rst,
	input  wire         flush,

	input  wire  [HI:1] addr,
	input  wire  [15:0] din,
	input  wire         rd,
	input  wire   [1:0] wr,
	output wire  [15:0] dout,
	output wire         busy,

	output wire         q_go,
	output wire         q_we,
	output wire  [HI:1] q_a,
	output wire   [1:0] q_n,
	output wire  [15:0] q_d,
	output wire   [1:0] q_be,
	output wire   [1:0] q_g,
	input  wire         q_ack,

	input  wire         v,
	input  wire   [4:0] vtag,
	input  wire   [1:0] vp,
	input  wire         vlast,
	input  wire  [31:0] vd
);

reg          rd_old = 1'b0, wr_old = 1'b0, need = 1'b0, wq = 1'b0, w2 = 1'b0, wchk = 1'b0, half = 1'b0;
reg   [HI:1] ra = 0, wa = 0, wa2 = 0;  // a write waits for its bank, and one more behind it
reg   [15:0] wd = 16'd0, wd2 = 16'd0;
reg    [1:0] wbe = 2'd0, wbe2 = 2'd0, ask = 2'b00, gen = 2'd0;   // ask[1] the half asked for, ask[0] the other
reg   [HI:5] t = 0, wl = 0;           // the line held; the line written
reg    [7:0] got = 8'd0;               // the longwords that are in
reg          live = 1'b0;              // the line may be used
reg    [4:2] cw = 3'd0;                // the longword it was asked for with
wire         fv   = v & vtag == {ID, gen};
wire         same = live & t == ra[HI:5];
wire         ok   = same & got[ra[4:2]];
assign busy = w2 | need;
assign q_go = wq | |ask;
assign q_we = wq;
assign q_a  = wq ? wa : {t, ask[1] ? cw[4] : ~cw[4], cw[3:2], 1'b0};
assign q_n  = 2'd3;
assign q_d  = wd;
assign q_be = wbe;
assign q_g  = gen;
always @(posedge clk) begin
	rd_old <= rd;
	wr_old <= |wr;
	wchk   <= 1'b0;
	if (q_ack) begin
		if (wq) begin wq <= w2; w2 <= 1'b0; wa <= wa2; wd <= wd2; wbe <= wbe2; end
		else if (ask[1]) ask[1] <= 1'b0; else ask[0] <= 1'b0;
	end
	if (fv) begin got[{half, vp}] <= 1'b1; if (vlast) half <= ~half; end
	if (need & ~wchk & ok) need <= 1'b0;
	if (need & ~wchk & ~same) begin
		t <= ra[HI:5]; cw <= ra[4:2]; half <= ra[4]; live <= 1'b1; got <= 8'd0; ask <= 2'b11; gen <= gen + 2'd1;
	end
	// a write into the line, or a flush: the next read asks again, and what is on its way is dropped
	if ((live & (flush | (wchk & t == wl))) | rst) begin live <= 1'b0; got <= 8'd0; ask <= 2'b00; gen <= gen + 2'd1; end
	if (rd & ~rd_old) begin ra <= addr; need <= 1'b1; end
	if (|wr & ~wr_old) begin
		wchk <= 1'b1; wl <= addr[HI:5]; wa2 <= addr; wd2 <= din; wbe2 <= wr;
		if (wq & ~q_ack) w2 <= 1'b1;
		else begin wq <= 1'b1; wa <= addr; wd <= din; wbe <= wr; end
	end
	if (rst) begin wq <= 1'b0; w2 <= 1'b0; need <= 1'b0; wchk <= 1'b0; end
end

(* ramstyle = "MLAB, no_rw_check" *) reg [31:0] l_mem [0:7];
integer i;
initial for (i = 0; i < 8; i = i + 1) l_mem[i] = 32'd0;
always @(posedge clk) if (fv) l_mem[{half, vp}] <= vd;
wire [31:0] w = l_mem[ra[4:2]];
assign dout = ra[1] ? w[15:0] : w[31:16];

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
