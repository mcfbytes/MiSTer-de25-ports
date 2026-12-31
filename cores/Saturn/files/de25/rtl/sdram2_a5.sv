// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sdram2_a5.sv -- the Saturn core's second SDRAM bus on MiSTer's module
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

// rtl/sdram2.sv's part under MISTER_DE25: work RAM-H cycle for cycle as there, and in the slots it leaves free every other
// memory the dual build keeps in DDR on a DE10. The schedule and its proof: de25/NOTES.md, "The dual-SDRAM revision"

module sdram2 #(
	parameter integer TR = 10          // two rows of the other banks every 2^TR clocks: 6144 pairs in 59 ms
)
(
	inout  wire [15:0] SDRAM_DQ,
	output wire [12:0] SDRAM_A,        // [12:11] are DQMH and DQML too
	output wire  [1:0] SDRAM_BA,
	output wire        SDRAM_nCS,      // 0 the module's first chip, 1 its second (initialised, never used)
	output wire        SDRAM_nWE,
	output wire        SDRAM_nRAS,
	output wire        SDRAM_nCAS,
	output wire        SDRAM_CLK,

	input  wire        en,             // SDRAM2_EN: while 0 every pin is let go of
	input  wire        init,           // a rise starts the initialisation again
	input  wire        clk,
	input  wire        clk_sys,        // clk / 2, in phase
	input  wire        quiesce,        // from the clock switch (any domain)
	output reg         parked,
	output reg         ready,          // initialised and tested
	output reg         lost,           // the module did not answer, or was switched off since: until the next configuration
	output reg   [2:0] why,            // of the test: {something answered, DQ[15:8] wrong, DQ[7:0] wrong}

	// work RAM-H: upstream's ports and timing
	input  wire [19:2] addr,
	input  wire [31:0] din,
	input  wire  [3:0] wr,
	input  wire        rd,
	input  wire        burst,
	output wire [31:0] dout,
	output wire        late,           // dout[15:0] is still on its way: at the next clk_sys edge it is in late_q, not in dout
	output reg  [15:0] late_q,
	output reg         stall,          // a read had to wait and its data is not due yet: the SH-2 does not look at busy
	input  wire        rfs,
	output wire        busy,

	// the others: a word written, or up to four longwords of a 16-byte line read from lo_a on, round the line
	output wire  [1:0] lo_free,        // by lo_a[4]: that bank takes a request
	input  wire        lo_want,        // somebody waits
	input  wire        lo_go,
	input  wire        lo_we,
	input  wire [23:1] lo_a,
	input  wire  [1:0] lo_n,           // longwords less one
	input  wire [15:0] lo_d,
	input  wire  [1:0] lo_be,
	input  wire  [4:0] lo_tag,
	output wire        lo_v,           // a longword of a read; reads of one tag come in order
	output wire  [4:0] lo_vtag,
	output wire  [1:0] lo_vp,          // its place in the line
	output wire        lo_vlast,
	output wire [31:0] lo_q
);

localparam [2:0] NOP = 3'b111, ACT = 3'b011, RD = 3'b101, WR = 3'b100, PRE = 3'b010, REF = 3'b001, LMR = 3'b000;
localparam [12:0] MODE = 13'b000_1_00_011_0_001;   // upstream's: CAS latency 3, bursts of two, single writes
integer k;

// ---- which of a clk_sys cycle's two clocks this is: the machine's requests rise in the first ----
reg  tog = 1'b0, tog_q = 1'b0, first1 = 1'b0;
always @(posedge clk_sys) tog <= ~tog;
// a register of its own; wrong at most in the clock clk_sys starts again in, when no request of ours waits
always @(posedge clk) begin tog_q <= tog; first1 <= tog == tog_q & ~first1; end

// ---- upstream's sequencer: busy, the four longwords of a line, the line ahead of a burst ----
reg  [3:0] st_num = 4'd15;
reg        rd_busy = 1'b0, wr_busy = 1'b0, is_read = 1'b0, is_write = 1'b0, is_refresh = 1'b0;
reg [19:2] address = 18'd0;
reg        old_rd = 1'b0, old_wr = 1'b0, old_rfs = 1'b0, cont = 1'b0, first = 1'b0;
reg  [1:0] burst_cnt = 2'd0;
reg        hold = 1'b0;                // a read came while its bank was not ready: it starts late, and busy lasts until then
wire       hr_e, hold_go;
(* preserve, dont_merge *) reg  [1:0] q_s = 2'b11;   // each memory its own: the SDC names them
reg        run = 1'b0, again = 1'b0;   // initialised; to be initialised again
wire       rd_e  = rd & ~old_rd, wr_e = |wr & ~old_wr, rfs_e = rfs & ~old_rfs;
wire       rd_line = rd_e & burst_cnt == 2'd0 & ~cont;
wire       rd_next = rd_e & burst_cnt == 2'd1 & cont & burst;
always @(posedge clk) begin
	if (!ready) begin
		st_num <= 4'd15; {is_read, is_write, is_refresh, rd_busy, wr_busy, cont, hold} <= 7'd0; burst_cnt <= 2'd0;
		{old_rd, old_wr, old_rfs} <= 3'd0;
	end
	else begin
		if (is_read | is_write | is_refresh) st_num <= st_num + 4'd1;
		old_rd <= rd; old_wr <= |wr; old_rfs <= rfs;
		if (rd_e) begin
			first <= 1'b0;
			burst_cnt <= burst_cnt + 2'd1;
			if (rd_line) begin address <= addr; first <= 1'b1; rd_busy <= 1'b1; is_read <= hr_e; hold <= ~hr_e; st_num <= hr_e ? 4'd1 : 4'd15; end
			if (rd_next) begin address <= address + 18'd4; is_read <= 1'b1; st_num <= 4'd0; end
			cont <= burst;
		end
		else if (wr_e) begin address <= addr; wr_busy <= 1'b1; is_write <= 1'b1; st_num <= 4'd1; end
		else if (rfs_e) begin is_refresh <= 1'b1; st_num <= 4'd1; end
		if (is_refresh && st_num == 4'd6) begin is_refresh <= 1'b0; st_num <= 4'd15; end
		if (is_read && st_num == 4'd9)  rd_busy <= 1'b0;
		if (is_write && st_num == 4'd4) wr_busy <= 1'b0;
		if (is_read && st_num == 4'd10) begin is_read <= 1'b0; st_num <= 4'd15; end
		if (is_write && st_num == 4'd6) begin is_write <= 1'b0; st_num <= 4'd15; end
		if (hold_go) begin hold <= 1'b0; is_read <= 1'b1; st_num <= 4'd1; end
	end
end
assign busy = rd_busy | wr_busy;

// ---- RAM-H's commands. t counts from the ACTIVE at 0: a read's READs are at 3, 5, 7, 9, a write's WRITEs at 3 and 4, a
// refresh's PRECHARGE at 5. The SH-2 reads 8 clocks after a write, also in its bank, and a write cannot be over by then. So
// a write waits for the 8 clocks: a read that comes goes first and takes the written bytes from here, the write follows it
localparam [1:0] H_NO = 2'd0, H_RD = 2'd1, H_WR = 2'd2, H_RF = 2'd3;
reg  [1:0] h_op = H_NO;
reg  [3:0] h_t  = 4'd0;
reg [19:2] h_a  = 18'd0;
reg [31:0] h_d  = 32'd0;
reg  [3:0] h_be = 4'd0;
reg  [9:0] h_row = 10'd0;              // the next row of RAM-H to refresh: the console asks far more often than needed
reg  [2:0] h_pt [0:1];                 // clocks until ACTIVE may follow, by bank
reg        wq_v = 1'b0;                // the write that waits
reg  [2:0] wq_t = 3'd0;                // its age: 7 is 8 clocks after the machine's request
reg [19:2] wq_a = 18'd0;               // these stay for the read's data until the next write
reg [31:0] wq_d = 32'd0;
reg  [3:0] wq_be = 4'd0;
reg        fw = 1'b0;                  // the line read holds the waiting write's longword
reg        b_q = 1'b0;
reg        rf_q = 1'b0;                // a refresh to start; the pulses come in pairs 8 clocks apart, and each pair gets one
reg  [3:0] rf_w = 4'd0;                // clocks until a pulse is a pair's first again
// the console may send no pulse for long (a DMA, a reset): from 4096 clocks after the last refresh on one goes behind a read, where
// nobody asks for 10 clocks more, and from 6144 on anywhere. So 1024 rows take 59 ms at most at the slowest rate
reg [12:0] rf_age = 13'd0;
reg        rf_due = 1'b0, rf_must = 1'b0, h_ar = 1'b0;      // h_ar: the first free clock after a read
initial begin h_pt[0] = 3'd0; h_pt[1] = 3'd0; end
wire       h_free = h_op == H_NO & ~|h_pt[0] & ~|h_pt[1];
assign     hold_go = hold & h_free & first1;
initial    stall = 1'b0;
always @(posedge clk) if (!ready) stall <= 1'b0; else if (rd_line) stall <= ~hr_e; else if (~hold & (~is_read | st_num >= 4'd6)) stall <= 1'b0;
// of the machine's signals only the read acts in its own clock, as the last choice before the pins' registers. That it may is
// known a clock ahead, as nothing starts in a second clock: hr_k is rd_line's terms and h_free. A read at any other time holds
reg        hr_k  = 1'b0;
always @(posedge clk) hr_k <= ready & ~again & tog == tog_q & ~first1 & h_op == H_NO & h_pt[0] <= 3'd1 & h_pt[1] <= 3'd1
	& burst_cnt == 2'd0 & ~cont & ~rd;
assign     hr_e  = rd & hr_k;
wire       hw_go = wq_v & wq_t == 3'd7 & first1 & h_free & ~hold & ~(cont & b_q);   // unless hr_e takes the clock
reg        hf_go = 1'b0;               // the same; a clock ahead as hr_k
always @(posedge clk) hf_go <= (rf_q | rf_due & h_ar | rf_must) & ready & tog == tog_q & ~first1 & h_op == H_NO & h_pt[0] <= 3'd1
	& h_pt[1] <= 3'd1 & ~wq_v & ~wr_e & ~hold & ~(cont & b_q);
wire [3:2] h_lw  = h_a[3:2] + {h_t[2:1] - 2'd1};       // t = 3, 5, 7, 9
// what the registers alone ask for (h_s*); the machine's request of this clock comes late in it and only overrules that
reg  [2:0] h_sc;
reg  [1:0] h_sb;
reg [12:0] h_sa;
wire       h_w1 = h_op == H_WR & h_t == 4'd3, h_w2 = h_op == H_WR & h_t == 4'd4;
always @(posedge clk) begin
	h_t   <= h_t + 4'd1;
	for (k = 0; k < 2; k = k + 1) if (h_pt[k] != 3'd0) h_pt[k] <= h_pt[k] - 3'd1;
	if ((h_op == H_RD && h_t == 4'd9) || h_w2 || (h_op == H_RF && h_t == 4'd5)) h_op <= H_NO;
	if (h_op == H_RD && h_t == 4'd9) begin h_pt[0] <= 3'd4; h_pt[1] <= 3'd4; end      // and a write's words keep off the read's
	if (h_w2) h_pt[h_a[19]] <= 3'd3;
	if (h_op == H_RF && h_t == 4'd5) h_pt[h_a[19]] <= 3'd2;
	if (h_op == H_RD && h_t == 4'd1) fw <= wq_v & wq_a[19:4] == h_a[19:4];
	if (wq_t != 3'd7) wq_t <= wq_t + 3'd1;
	b_q <= burst;
	if (rf_w != 4'd0) rf_w <= rf_w - 4'd1;
	if (first1) rf_q <= 1'b0;
	if (!(&rf_age)) rf_age <= rf_age + 13'd1;
	rf_due  <= rf_age[12] & ready & ~again & ~q_s[1]; rf_must <= rf_age[12] & rf_age[11] & ready & ~again & ~q_s[1];
	if (h_op == H_RD && h_t == 4'd9) h_ar <= 1'b1; else if (first1 && h_free) h_ar <= 1'b0;
	if (rfs_e & ready & rf_w == 4'd0) begin rf_q <= 1'b1; rf_w <= 4'd15; end
	if (hr_e)                  begin h_op <= H_RD; h_t <= 4'd1;  h_a <= addr; end
	else if (hold_go)          begin h_op <= H_RD; h_t <= 4'd1;  h_a <= address; end
	else if (rd_next & ready)  begin h_op <= H_RD; h_t <= 4'd15; h_a <= address + 18'd4; end   // ACTIVE two clocks on
	else if (hw_go)            begin h_op <= H_WR; h_t <= 4'd1;  h_a <= wq_a; h_d <= wq_d; h_be <= wq_be; wq_v <= 1'b0; end
	else if (hf_go)            begin h_op <= H_RF; h_t <= 4'd1;  h_a <= {h_row, 8'd0}; h_row <= h_row + 10'd1; rf_age <= 13'd0; rf_due <= 1'b0; rf_must <= 1'b0; end
	if (wr_e) begin wq_v <= 1'b1; wq_t <= 3'd1; wq_a <= addr; wq_d <= din; wq_be <= wr; end
	if (!ready) begin h_op <= H_NO; wq_v <= 1'b0; rf_q <= 1'b0; h_ar <= 1'b0; end
end
always @* begin
	h_sc = NOP; h_sb = {1'b0, h_a[19]}; h_sa = 13'd0;
	if (h_op == H_RD && h_t == 4'd0) begin h_sc = ACT; h_sa = {4'd0, h_a[18:10]}; end
	else if (h_op == H_RD && h_t[0] && h_t >= 4'd3 && h_t <= 4'd9) begin h_sc = RD; h_sa = {2'b00, h_t == 4'd9, 1'b0, h_a[9:4], h_lw, 1'b0}; end
	else if (h_w1) begin h_sc = WR; h_sa = {~h_be[3:2], 1'b0, 1'b0, h_a[9:2], 1'b0}; end
	else if (h_w2) begin h_sc = WR; h_sa = {~h_be[1:0], 1'b1, 1'b0, h_a[9:2], 1'b1}; end
	else if (h_op == H_RF && h_t == 4'd5) h_sc = PRE;
	else if (hold_go) begin h_sc = ACT; h_sb = {1'b0, address[19]}; h_sa = {4'd0, address[18:10]}; end
	else if (hw_go) begin h_sc = ACT; h_sb = {1'b0, wq_a[19]}; h_sa = {4'd0, wq_a[18:10]}; end
	else if (hf_go) begin h_sc = ACT; h_sb = {1'b0, h_row[9]}; h_sa = {4'd0, h_row[8:0]}; end
end

// ---- the other two banks, 2 and 3: one request each, 16 bytes of an address in turn. A read closes its row; a write
// leaves it open for a few clocks, since VDP1 and the DMAs write one row word by word
reg  [1:0] x_v = 2'b00, x_open = 2'b00, x_we = 2'b00, x_same = 2'b00;
reg  [1:0] x_rcd [0:1];                // clocks until READ or WRITE may follow ACTIVE
reg  [2:0] x_pre [0:1];                // clocks until ACTIVE may follow
reg  [2:0] x_ras [0:1];                // clocks until PRECHARGE may follow
reg  [3:0] x_lng [0:1];                // clocks an open row still waits for the next write
reg [23:5] x_a [0:1];
reg [23:11] x_row [0:1];
reg  [3:1] x_w [0:1];
reg  [1:0] x_n [0:1], x_be [0:1];
reg [15:0] x_d [0:1];
reg  [4:0] x_t [0:1];
reg        x_old = 1'b0;               // the one asked for first
initial for (k = 0; k < 2; k = k + 1) begin
	x_rcd[k] = 2'd0; x_pre[k] = 3'd0; x_ras[k] = 3'd0; x_lng[k] = 4'd0; x_a[k] = 19'd0; x_row[k] = 13'd0; x_w[k] = 3'd0; x_n[k] = 2'd0;
	x_t[k] = 5'd0; x_be[k] = 2'd0; x_d[k] = 16'd0;
end
reg  [4:0] rd_h = 5'd0;                // a READ 1 to 5 clocks ago
reg        rf_on = 1'b0;               // the refresh has the two banks
reg  [2:0] rf_st = 3'd0;
reg  [3:0] rf_t0 = 4'd0, rf_t1 = 4'd0;
reg  [3:0] owe = 4'd0;
reg [12:0] rf_n = 13'd0;               // rows 0 to 2047, then 4096 to 8191 (the cartridge's)
wire [12:0] rf_row = {|rf_n[12:11], rf_n[12:0] >= 13'd4096, rf_n[10:0]};
wire       t_free;                     // the test does not use the port
assign lo_free = ~x_v & {2{run & ~rf_on & ~q_s[1] & t_free}};

wire       h_use = h_sc != NOP;        // this and the choices (c*_) are the registers' alone: a request only cancels them
// every ACTIVE is in a first clock, so that two are two clocks (tRRD) apart
wire       a_ok  = first1 & ~h_use;
// a READ's data keeps off RAM-H's (the same parity, so the slot decides) and off its write's, from two clocks before its ACTIVE
wire       w_near = wq_v & wq_t >= 3'd5 & h_op != H_RD & h_pt[0] <= 3'd2;
wire       r_ok  = ~first1 & ~h_use & ~(h_op == H_WR) & ~w_near;
wire       w_ok  = ~h_use & ~|rd_h;
wire [1:0] act_w, rd_w, wr_w, cl_w;
genvar g;
generate for (g = 0; g < 2; g = g + 1) begin : gb
	// A[12:11] are the masks of the word a READ gave the clock before: a high row waits for it
	assign act_w[g] = x_v[g] & ~x_open[g] & x_pre[g] == 3'd0 & ~(|x_a[g][23:22] & rd_h[0]);
	wire   hit      = x_v[g] & x_open[g] & x_same[g] & x_rcd[g] == 2'd0;
	assign rd_w[g]  = hit & ~x_we[g] & ~(x_old != g[0] & x_v[1 - g] & ~x_we[1 - g] & x_t[0] == x_t[1]);
	assign wr_w[g]  = hit & x_we[g];
	assign cl_w[g]  = x_open[g] & x_ras[g] == 3'd0 & (x_v[g] ? ~x_same[g] : (x_lng[g] == 4'd0 | rf_on | q_s[1]));
end endgenerate
wire       s_r = rd_w[x_old] ? x_old : ~x_old, s_a = act_w[x_old] ? x_old : ~x_old, s_w = wr_w[x_old] ? x_old : ~x_old;
wire       s_c = cl_w[x_old] ? x_old : ~x_old;
wire       cr_ = r_ok & |rd_w, ca_ = a_ok & |act_w, cw_ = w_ok & |wr_w & ~cr_ & ~ca_, cc_ = ~h_use & |cl_w & ~cr_ & ~ca_ & ~cw_;
wire       d_r = cr_,                  // at the second clocks, where no request comes
           d_a = ca_ & ~hr_e, d_w = cw_ & ~hr_e, d_c = cc_ & ~hr_e;
wire       rf_ok = a_ok & ~(rf_row[12] & rd_h[0]);
wire       ra0_ = rf_st == 3'd1 & rf_ok & x_pre[0] == 3'd0 & x_pre[1] == 3'd0, ra1_ = rf_st == 3'd2 & rf_ok;
wire       rp0_ = rf_st == 3'd3 & ~h_use & rf_t0 >= 4'd5, rp1_ = rf_st == 3'd4 & ~h_use & rf_t1 >= 4'd5;
wire       rf_a0 = ra0_ & ~hr_e, rf_a1 = ra1_ & ~hr_e, rf_p0 = rp0_ & ~hr_e, rf_p1 = rp1_ & ~hr_e;
wire       x_go, x_gwe;
wire       c_rd;                       // this clock's command is a READ
wire [23:1] x_ga;
wire [1:0] x_gn, x_gbe;
wire [15:0] x_gd;
wire [4:0] x_gt;
wire       gb1 = x_ga[4];
reg [TR-1:0] tick = {TR{1'b0}};
always @(posedge clk) begin
	q_s  <= {q_s[0], quiesce};
	rd_h <= {rd_h[3:0], c_rd};
	tick <= tick + 1'd1;
	for (k = 0; k < 2; k = k + 1) begin
		if (x_rcd[k] != 2'd0) x_rcd[k] <= x_rcd[k] - 2'd1;
		if (x_pre[k] != 3'd0) x_pre[k] <= x_pre[k] - 3'd1;
		if (x_ras[k] != 3'd0) x_ras[k] <= x_ras[k] - 3'd1;
		if (x_lng[k] != 4'd0) x_lng[k] <= x_lng[k] - 4'd1;
	end
	if (d_a) begin x_open[s_a] <= 1'b1; x_same[s_a] <= 1'b1; x_row[s_a] <= x_a[s_a][23:11]; x_rcd[s_a] <= 2'd2; x_ras[s_a] <= 3'd4; end
	if (d_r) begin
		x_w[s_r][3:2] <= x_w[s_r][3:2] + 2'd1; x_n[s_r] <= x_n[s_r] - 2'd1;
		if (x_n[s_r] == 2'd0) begin x_v[s_r] <= 1'b0; x_open[s_r] <= 1'b0; x_pre[s_r] <= 3'd4; x_old <= ~s_r; end
	end
	if (d_w) begin x_v[s_w] <= 1'b0; x_ras[s_w] <= 3'd1; x_lng[s_w] <= 4'd15; x_old <= ~s_w; end
	if (d_c) begin x_open[s_c] <= 1'b0; x_pre[s_c] <= 3'd2; end
	if (x_go) begin
		x_v[gb1] <= 1'b1; x_we[gb1] <= x_gwe; x_a[gb1] <= x_ga[23:5]; x_w[gb1] <= x_ga[3:1]; x_n[gb1] <= x_gn; x_be[gb1] <= x_gbe;
		x_d[gb1] <= x_gd; x_t[gb1] <= x_gt; x_same[gb1] <= x_ga[23:11] == x_row[gb1];
		if (!x_v[~gb1]) x_old <= gb1;
	end
	// the refresh of the two banks: when nobody asks, or when four are owed
	owe <= owe + {3'd0, &tick & ~&owe} - {3'd0, rf_p1};
	if (!rf_on && run && !q_s[1] && !again && !x_go && |owe && (!lo_want || owe[3:2] != 2'd0)) rf_on <= 1'b1;   // take no more, then start
	if (rf_on && rf_st == 3'd0 && !(|x_v) && !(|x_open)) rf_st <= 3'd1;
	rf_t0 <= rf_t0 + {3'd0, ~&rf_t0}; rf_t1 <= rf_t1 + {3'd0, ~&rf_t1};
	if (rf_a0) begin rf_st <= 3'd2; rf_t0 <= 4'd1; end
	if (rf_a1) begin rf_st <= 3'd3; rf_t1 <= 4'd1; end
	if (rf_p0) begin rf_st <= 3'd4; x_pre[0] <= 3'd2; end
	if (rf_p1) begin rf_st <= 3'd0; x_pre[1] <= 3'd2; rf_on <= 1'b0; rf_n <= rf_n == 13'd6143 ? 13'd0 : rf_n + 13'd1; end
	if (!run) begin x_v <= 2'b00; x_open <= 2'b00; rf_on <= 1'b0; rf_st <= 3'd0; end
end

// ---- initialisation: 300 us of clock at power-up, then both chips: precharge, eight refreshes, the mode with BA 0 ----
reg [15:0] ini = 16'd0;                // [15] the wait is over, [9:4] the step, [3:0] 16 clocks a step
reg        init_q = 1'b1;
reg  [2:0] i_cmd = NOP;
reg        i_chip = 1'b0;
reg  [5:0] still = 6'd0;
wire       idle = ~|x_v & ~|x_open & ~rf_on & h_op == H_NO & ~wq_v & ~hold & ~rf_q & ~x_go & ~is_read & ~is_write & ~is_refresh;
initial begin parked = 1'b0; ready = 1'b0; lost = 1'b0; end
always @(posedge clk) begin
	init_q <= init;
	i_cmd  <= NOP;
	i_chip <= ini[4];
	still  <= idle ? still + {5'd0, ~&still} : 6'd0;
	parked <= q_s[1] & &still & run;
	if (init & ~init_q) again <= 1'b1;
	if (run && again) begin
		if (&still && !q_s[1]) begin run <= 1'b0; ini <= 16'h8000; again <= 1'b0; end
	end
	else if (!run) begin
		ini <= ini + 16'd1;
		if (ini[15] && ini[3:0] == 4'd8) case (ini[9:5])
			5'd3:    i_cmd <= PRE;
			5'd4, 5'd5, 5'd6, 5'd7, 5'd8, 5'd9, 5'd10, 5'd11: i_cmd <= REF;
			5'd12:   i_cmd <= LMR;
			default: ;
		endcase
		if (ini[15] && ini[9:0] == {5'd13, 5'd31}) run <= 1'b1;
	end
end

// ---- the module answers? sixteen words, each data line high in one and low in one, written and read at 0x17FFE0 ----
reg  [5:0] tn = 6'd0;                  // 0 to 15 the writes, 16 and 17 the reads, 18 waits for the words
reg  [3:0] tg = 4'd0;
wire       tbad = |why[1:0];
initial why = 3'd0;
reg  [2:0] en_s = 3'd0;
localparam [4:0] T_TAG = 5'h1F;
function [15:0] tw(input [3:0] n); tw = (16'd1 << n) ^ {16{n[0]}}; endfunction
wire       t_on = run & ~ready & ~again;
wire       lo_vr;
wire [31:0] t_df = lo_q ^ {tw({tg[2:0], 1'b0}), tw({tg[2:0], 1'b1})};
wire       tb   = tn[4] ? tn[0] : tn[3];
wire       t_go = t_on & tn < 6'd18 & ~x_v[tb] & ~rf_on & ~q_s[1];
assign t_free = ready & ~again;
assign x_go  = t_go | (lo_go & t_free);
assign x_gwe = t_free ? lo_we : ~tn[4];
assign x_ga  = t_free ? lo_a  : {2'b00, 17'h0BFFF, tb, tn[4] ? 3'd0 : tn[2:0]};
assign x_gn  = t_free ? lo_n  : 2'd3;
assign x_gd  = t_free ? lo_d  : tw(tn[3:0]);
assign x_gbe = t_free ? lo_be : 2'b11;
assign x_gt  = t_free ? lo_tag : T_TAG;
always @(posedge clk) begin
	en_s <= {en_s[1:0], en};
	if (!run || again) begin tn <= 6'd0; tg <= 4'd0; if (!lost) why <= 3'd0; ready <= 1'b0; end
	else if (!ready) begin
		if (t_go) tn <= tn + 6'd1;
		if (lo_vr) begin
			tg <= tg + 4'd1;
			why[1:0] <= why[1:0] | {|t_df[31:24] | |t_df[15:8], |t_df[23:16] | |t_df[7:0]};
			// a bus nobody drives reads ones, or for a while what was written last, 7FFF: so a 0 in [14:0] is an answer
			if (~&lo_q[30:16] | ~&lo_q[14:0]) why[2] <= 1'b1;
		end
		if (tg == 4'd8) begin ready <= 1'b1; if (tbad) lost <= 1'b1; end
	end
	if (ready && !en_s[2]) lost <= 1'b1;   // its contents are gone: only a new load of the core brings them back
end

// ---- the command of this clock: the registers' choice, then the request that overrules or cancels it. An address without
// its command does no harm: a choice keeps A[12:11], the masks, clear after a READ by itself ----
reg  [2:0] cs;
reg        c_chip;
reg  [1:0] cs_ba;
reg [12:0] cs_a;
always @* begin
	cs = NOP; c_chip = 1'b0; cs_ba = 2'd0; cs_a = 13'd0;
	if (!run) begin cs = i_cmd; c_chip = i_chip; cs_a = i_cmd == LMR ? MODE : i_cmd == PRE ? 13'h0400 : 13'd0; end
	else if (h_use) begin cs = h_sc; cs_ba = h_sb; cs_a = h_sa; end
	else if (cr_) begin cs = RD; cs_ba = {1'b1, s_r}; cs_a = {2'b00, x_n[s_r] == 2'd0, 1'b0, x_a[s_r][10:5], x_w[s_r][3:2], 1'b0}; end
	else if (ca_) begin cs = ACT; cs_ba = {1'b1, s_a}; cs_a = x_a[s_a][23:11]; end
	else if (cw_) begin cs = WR; cs_ba = {1'b1, s_w}; cs_a = {~x_be[s_w], 2'b00, x_a[s_w][10:5], x_w[s_w]}; end
	else if (cc_) begin cs = PRE; cs_ba = {1'b1, s_c}; end
	else if (ra0_ | ra1_) begin cs = ACT; cs_ba = {1'b1, ra1_}; cs_a = rf_row; end
	else if (rp0_ | rp1_) begin cs = PRE; cs_ba = {1'b1, rp1_}; end
end
wire  [2:0] c_cmd = hr_e ? ACT : cs;
wire  [1:0] c_ba  = hr_e ? {1'b0, addr[19]} : cs_ba;
wire [12:0] c_a   = hr_e ? {4'd0, addr[18:10]} : cs_a;
wire        c_oe  = run & cs == WR;    // not a matter of hr_e: a WRITE it overrules is on the data lines for a clock without its command
wire [15:0] c_dq  = h_w1 ? h_d[31:16] : h_w2 ? h_d[15:0] : x_d[s_w];
assign c_rd = run & cs == RD;

// the pins: every output from its own register, the data's without a clock enable (it sits in the I/O cell)
reg [15:0] dq_o  = 16'd0;
reg        dq_oe = 1'b0;
reg  [2:0] p_cmd = NOP;
reg        p_ncs = 1'b0;
reg  [1:0] p_ba  = 2'd0;
reg [12:0] p_a   = 13'd0;
wire       pin_oe;                     // the switch, from a register on clk
always @(posedge clk) begin
	p_cmd <= c_cmd;
	p_ncs <= c_chip;
	p_ba  <= c_ba;
	p_a   <= c_a;
	dq_o  <= c_dq;
	dq_oe <= c_oe & en_s[1];
end
assign {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = pin_oe ? p_cmd : 3'bZ;
assign SDRAM_nCS = pin_oe ? p_ncs : 1'bZ;
assign SDRAM_BA  = pin_oe ? p_ba : 2'bZ;
assign SDRAM_A   = pin_oe ? p_a : 13'bZ;
assign SDRAM_DQ = dq_oe ? dq_o : 16'hZZZZ;
de25_sdram2_clk sdram_clk(.clk(clk), .en(en_s[1]), .pin_oe(pin_oe), .SDRAM_CLK(SDRAM_CLK));

// ---- the data: a read at p has its words in d0 at p+5 and p+6 ----
reg [15:0] d0, d1;
reg  [5:0] rp_v = 6'd0, rp_h = 6'd0, rp_f = 6'd0;   // a READ 1 to 6 clocks ago, whether it is RAM-H's, and its fw
reg  [7:0] rp_x [0:5];                 // {last, tag, place} or RAM-H's address [4:2]
wire [31:0] h_w;
initial for (k = 0; k < 6; k = k + 1) rp_x[k] = 8'd0;
always @(posedge clk) begin
	d0   <= SDRAM_DQ;
	d1   <= d0;
	rp_v <= {rp_v[4:0], c_rd};
	rp_h <= {rp_h[4:0], h_use};
	rp_f <= {rp_f[4:0], fw};
	rp_x[0] <= h_use ? {5'd0, h_a[4], h_lw} : {x_n[s_r] == 2'd0, x_t[s_r], x_w[s_r][3:2]};
	for (k = 1; k < 6; k = k + 1) rp_x[k] <= rp_x[k-1];
end
// RAM-H's two lines: a half longword each, since the halves come a clock apart; the waiting write's bytes replace the chip's
wire        f_hi = rp_f[4] & rp_x[4][1:0] == wq_a[3:2], f_lo = rp_f[5] & rp_x[5][1:0] == wq_a[3:2];
wire [15:0] d_hi = {f_hi & wq_be[3] ? wq_d[31:24] : d0[15:8], f_hi & wq_be[2] ? wq_d[23:16] : d0[7:0]};
wire [15:0] d_lo = {f_lo & wq_be[1] ? wq_d[15:8]  : d0[15:8], f_lo & wq_be[0] ? wq_d[7:0]   : d0[7:0]};
sat_a5_mlab #(.W(16), .AW(3)) h_hi (.clk(clk), .we(rp_v[4] & rp_h[4]), .d(d_hi), .wa(rp_x[4][2:0]), .ra(addr[4:2]), .q(h_w[31:16]));
sat_a5_mlab #(.W(16), .AW(3)) h_lo (.clk(clk), .we(rp_v[5] & rp_h[5]), .d(d_lo), .wa(rp_x[5][2:0]), .ra(addr[4:2]), .q(h_w[15:0]));
// upstream's bypass takes d0 for the first longword's low half in the very clock it arrives. From the pin's register that is
// half the clock gone, so here it goes one flop far, and the SH-2's bus controller puts it in its place after the edge
assign dout     = h_w;
assign late     = first && st_num <= 4'd9;
initial late_q = 16'd0;
always @(posedge clk_sys) late_q <= d_lo;
assign lo_vr    = rp_v[5] & ~rp_h[5];
assign lo_v     = lo_vr & lo_vtag != T_TAG;
assign lo_vp    = rp_x[5][1:0];
assign lo_vtag  = rp_x[5][6:2];
assign lo_vlast = rp_x[5][7];
assign lo_q     = {d1, d0};

endmodule

`default_nettype wire
