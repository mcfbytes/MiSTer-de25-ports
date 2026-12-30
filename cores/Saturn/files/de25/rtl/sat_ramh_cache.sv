// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sat_ramh_cache.sv -- the cache of the Saturn's high work RAM on the DE25-Nano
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

// RAM-H's cache in front of the fabric-side LPDDR4: 16 KB, 4 ways of 128 x 32 bytes, written through, the half asked for
// first, the next line ahead. The client's rules are upstream's (de25/NOTES.md, "Design")

module sat_ramh_cache
(
	input  wire        clk,
	input  wire        rst,            // one clock: forget everything (words on their way are not given back)

	input  wire [19:2] addr,
	input  wire [31:0] din,
	input  wire        rd,
	input  wire  [3:0] wr,
	output wire [31:0] dout,
	output wire        busy,

	output wire        wq,             // a write for the memory
	output wire [19:2] wq_addr,
	output wire [31:0] wq_data,
	output wire  [3:0] wq_be,
	input  wire        wq_ack,

	output wire        rq,             // a read of 16 bytes; rq_pf: fetched ahead, so it may wait
	output wire        rq_pf,
	output wire [19:4] rq_addr,
	output wire        rq_m,
	input  wire        rq_ack,

	input  wire        fill_we,        // its two words
	input  wire        fill_m,
	input  wire        fill_half,
	input  wire        fill_beat,
	input  wire [63:0] fill_d
);

wire [14:0] line  = addr[19:5];
wire        sel4k = addr[19:12] == 8'd0;
integer i;

wire wf_empty, wf_full;

// ---- the edges ----
reg  rd_old = 1'b0, wr_old = 1'b0, l1 = 1'b0, w1 = 1'b0, hold_r = 1'b0, hold_w = 1'b0;
wire wr_edge = |wr & ~wr_old;
reg  [3:0] wr_q = 4'd0;                // the last write's bytes
always @(posedge clk) begin
	rd_old <= rd;
	wr_old <= |wr;
	if (|wr) wr_q <= wr;
	l1     <= rd & ~rd_old & ~sel4k & ~rst;
	w1     <= wr_edge & ~sel4k & ~rst;
end
wire look = l1 | hold_r;
wire lw   = w1 | hold_w;

// ---- the tags: {replace[1:0], v[3:0], tag3, tag2, tag1, tag0}; a second copy answers for the line to fetch ahead ----
reg         sweep = 1'b1;
reg   [6:0] sw_i  = 7'd0;
wire        tw;
wire  [6:0] tw_i;
wire [37:0] tw_d;
wire [37:0] tq, tq2;
reg  [14:0] pf_line = 15'd0;
sat_a5_sdp #(.AW(7), .BYTES(1), .BSIZE(38)) tags (.wclk(clk), .we(tw), .be(1'b1), .waddr(tw_i), .wdata(tw_d),
	.rclk(clk), .raddr(addr[11:5]), .q(tq));
sat_a5_sdp #(.AW(7), .BYTES(1), .BSIZE(38)) tags2(.wclk(clk), .we(tw), .be(1'b1), .waddr(tw_i), .wdata(tw_d),
	.rclk(clk), .raddr(pf_line[6:0]), .q(tq2));
wire [3:0] hit, hit2;
genvar g;
generate for (g = 0; g < 4; g = g + 1) begin : g_hit
	assign hit[g]  = tq[32+g]  & tq[8*g +: 8]  == addr[19:12];
	assign hit2[g] = tq2[32+g] & tq2[8*g +: 8] == pf_line[14:7];
end endgenerate

// ---- lines on their way: two, each fetched as two halves ----
reg   [1:0] mv = 2'b00, mpf = 2'b00, crit = 2'b00;
reg  [14:0] ml [0:1];
reg   [1:0] mw [0:1];
reg   [1:0] need [0:1], got [0:1], got_q [0:1];
initial for (i = 0; i < 2; i = i + 1) begin ml[i] = 15'd0; mw[i] = 2'd0; need[i] = 2'b00; got[i] = 2'b00; got_q[i] = 2'b00; end
wire  [1:0] im    = {mv[1] & ml[1] == line,    mv[0] & ml[0] == line};
wire  [1:0] im2   = {mv[1] & ml[1] == pf_line, mv[0] & ml[0] == pf_line};
wire        block = (im[0] & ~got_q[0][addr[4]]) | (im[1] & ~got_q[1][addr[4]]);
wire        free  = ~&mv;
wire        fm    = mv[0];             // the free one

// ---- a write that hits updates the line, in a clock no fill uses ----
reg         wu = 1'b0, wu_d = 1'b0;
reg  [11:2] wu_a;
reg  [31:0] wu_q;
reg   [3:0] wu_be, wu_w;
wire        wu_go = wu & ~fill_we;

wire ok       = |hit & ~block & ~wu & ~wu_d & ~sweep;
wire w_wait   = |im | wu | sweep;
assign busy   = wf_full | sweep | (look & ~ok) | (lw & w_wait);

// ---- allocation ----
reg         tw_q = 1'b0;               // the tags have just changed: what was read may be old
wire        al   = look & ~|hit & ~|im & free & ~tw_q & ~sweep;
reg   [1:0] pst  = 2'd0;               // the line ahead: 0 none, 1 its tags are read, 2 looked up
wire        pf_no = |hit2 | |im2 | pf_line[14:7] == 8'd0;
wire        pal  = pst == 2'd2 & ~pf_no & mv == 2'b00 & ~look & ~tw_q & ~sweep;
wire [37:0] rmw  = al ? tq : tq2;
wire  [1:0] vw   = rmw[37:36];
wire [14:0] nl   = al ? line : pf_line;
reg  [35:0] rmw_n;
always @* begin
	rmw_n = rmw[35:0];
	rmw_n[8*vw +: 8] = nl[14:7];
	rmw_n[32+vw]     = 1'b1;
end
assign tw   = sweep | al | pal;
assign tw_i = sweep ? sw_i : nl[6:0];
assign tw_d = sweep ? 38'd0 : {vw + 2'd1, rmw_n};

// ---- the reads to ask for: first a half the machine waits for ----
wire [1:0] ask  = {mv[1] & |need[1], mv[0] & |need[0]};
wire       pick = (ask[0] & ~mpf[0]) ? 1'b0 : (ask[1] & ~mpf[1]) ? 1'b1 : ~ask[0];
wire       half = need[pick][crit[pick]] ? crit[pick] : ~crit[pick];
assign rq      = |ask;
assign rq_pf   = mpf[pick];
assign rq_addr = {ml[pick], half};
assign rq_m    = pick;

reg [14:0] pl0 = 15'd0, pl1 = 15'd0;   // the last two lines fetched ahead: their first use asks for the next
integer m;
always @(posedge clk) begin
	tw_q <= tw;
	wu_d <= wu_go;
	if (wu_go) wu <= 1'b0;
	hold_r <= look & ~ok;
	hold_w <= lw & w_wait;
	if (lw & ~w_wait & |hit) begin
		wu <= 1'b1; wu_a <= addr[11:2]; wu_q <= din; wu_be <= wr_q; wu_w <= hit;
	end

	for (m = 0; m < 2; m = m + 1) begin
		got_q[m] <= got[m];
		if (&got_q[m]) mv[m] <= 1'b0;
		if (look & im[m] & ~got_q[m][addr[4]]) begin mpf[m] <= 1'b0; crit[m] <= addr[4]; end
	end
	if (fill_we & fill_beat) got[fill_m][fill_half] <= 1'b1;
	if (rq_ack) need[pick][half] <= 1'b0;
	if (al | pal) begin
		mv[fm]    <= 1'b1;
		mpf[fm]   <= ~al;
		crit[fm]  <= al & addr[4];
		ml[fm]    <= nl;
		mw[fm]    <= vw;
		need[fm]  <= 2'b11;
		got[fm]   <= 2'b00;
		got_q[fm] <= 2'b00;
	end

	case (pst)
		2'd1:    pst <= 2'd2;
		2'd2:    if (tw_q) pst <= 2'd1; else if (pf_no | pal) pst <= 2'd0;
		default: ;
	endcase
	if (pal) begin pl0 <= pf_line; pl1 <= pl0; end
	if (al | (look & ok & (line == pl0 | line == pl1))) begin pf_line <= line + 15'd1; pst <= 2'd1; end

	if (sweep) begin sw_i <= sw_i + 7'd1; if (&sw_i) sweep <= 1'b0; end
	if (rst) begin
		sweep <= 1'b1; sw_i <= 7'd0; mv <= 2'b00; hold_r <= 1'b0; hold_w <= 1'b0; wu <= 1'b0; pst <= 2'd0;
		pl0 <= 15'd0; pl1 <= 15'd0;
	end
end
// ---- the data: a way is two 512 x 32 RAMs, word 0 of a 64-bit word in the first ----
wire [63:0] dq [0:3];
generate for (g = 0; g < 4; g = g + 1) begin : g_way
	wire       f    = fill_we & mw[fill_m] == g[1:0];
	wire [8:0] wa   = fill_we ? {ml[fill_m][6:0], fill_half, fill_beat} : wu_a[11:3];
	wire [3:0] be_e = fill_we ? 4'hF : wu_be & {4{~wu_a[2]}}, be_o = fill_we ? 4'hF : wu_be & {4{wu_a[2]}};
	wire       we   = f | (wu_go & wu_w[g]);
	sat_a5_sdp #(.AW(9), .BYTES(4), .BSIZE(8)) even(.wclk(clk), .we(we), .be(be_e), .waddr(wa),
		.wdata(fill_we ? fill_d[63:32] : wu_q), .rclk(clk), .raddr(addr[11:3]), .q(dq[g][63:32]));
	sat_a5_sdp #(.AW(9), .BYTES(4), .BSIZE(8)) odd (.wclk(clk), .we(we), .be(be_o), .waddr(wa),
		.wdata(fill_we ? fill_d[31:0]  : wu_q), .rclk(clk), .raddr(addr[11:3]), .q(dq[g][31:0]));
end endgenerate
wire [63:0] hq = ({64{hit[0]}} & dq[0]) | ({64{hit[1]}} & dq[1]) | ({64{hit[2]}} & dq[2]) | ({64{hit[3]}} & dq[3]);

// upstream's 4 KB at the start of RAM-H, which never waits
wire [31:0] q4k;
sat_a5_sdp #(.AW(10), .BYTES(4), .BSIZE(8)) low4k(.wclk(clk), .we(|wr & sel4k), .be(wr), .waddr(addr[11:2]), .wdata(din),
	.rclk(clk), .raddr(addr[11:2]), .q(q4k));
assign dout = sel4k ? q4k : addr[2] ? hq[31:0] : hq[63:32];

// ---- the writes for the memory, eight deep as upstream's ----
sat_ddr_fifo #(.W(54), .L(3)) wfifo(.clk(clk), .rst(rst), .d({addr, wr, din}), .wr(wr_edge), .rd(wq_ack),
	.q({wq_addr, wq_be, wq_data}), .empty(wf_empty), .full(wf_full));
assign wq = ~wf_empty;

endmodule


// ddr_infifo of rtl/ddram.sv: a write into a full one is lost, so its client watches `full`
module sat_ddr_fifo #(parameter W = 54, L = 3)
(
	input  wire         clk,
	input  wire         rst,
	input  wire [W-1:0] d,
	input  wire         wr,
	input  wire         rd,
	output wire [W-1:0] q,
	output wire         empty,
	output wire         full
);

(* ramstyle = "MLAB, no_rw_check" *) reg [W-1:0] f_mem [0:2**L-1];
reg [L-1:0] ra = {L{1'b0}}, wa = {L{1'b0}};
reg   [L:0] n = {(L+1){1'b0}};
integer i;
initial for (i = 0; i < 2**L; i = i + 1) f_mem[i] = {W{1'b0}};
wire we = wr & ~full, re = rd & ~empty;
always @(posedge clk) begin
	if (we) f_mem[wa] <= d;
	wa <= wa + {{(L-1){1'b0}}, we};
	ra <= ra + {{(L-1){1'b0}}, re};
	n  <= n + {{L{1'b0}}, we} - {{L{1'b0}}, re};
	if (rst) begin ra <= {L{1'b0}}; wa <= {L{1'b0}}; n <= {(L+1){1'b0}}; end
end
assign q     = f_mem[ra];
assign empty = n == 0;
assign full  = n[L];

endmodule

`default_nettype wire
