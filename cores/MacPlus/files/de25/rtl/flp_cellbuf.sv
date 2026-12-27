// SPDX-License-Identifier: GPL-3.0-or-later
// flp_cellbuf -- se30_flp_encoder.v's tbuf (524,288 cells, one bit each, two ports) kept as bytes: an M20K's two-port
// mode is 10 bits wide at the least, and a bit-wide buffer takes 256 of them a drive. This takes 32.
//
// Port A, the drive: cells are written into a queue of bytes, merged into the RAM by read, modify, write in the
// clocks with c16_en high; its read is good after every clock with c16_en low, and used only with c16_en high.
// Port B, the encoder: its cells come in order and are gathered into whole bytes; the decoder's and the saver's reads
// are good one clock after the address, as in the original. Both reads see cells still on their way to the RAM.
// The reasoning and the hand trace are in de25/NOTES.md, "The FDHD's track buffer".

module flp_cellbuf
(
	input             clk,
	input             reset_n,
	input             c16_en,      // every other clock

	input      [18:0] a_addr,
	input             a_we,
	input             a_wbit,
	output            a_bit,
	output            a_pend,      // a cell of the drive is not in the RAM yet

	input      [18:0] b_addr,      // the write's address too
	input             b_we,
	input             b_wbit,
	input             b_idle,      // the encoder writes no more: a part-filled byte goes to the RAM
	output            b_bit,

	output reg        overflow     // never set: for the bench
);

wire [15:0] a_byte = a_addr[18:3], b_byte = b_addr[18:3];
wire  [7:0] a_1 = 8'd1 << a_addr[2:0], b_1 = 8'd1 << b_addr[2:0];

// ---- port A's queue, entry 0 the oldest
reg         v0, v1, v2;
reg  [15:0] q0a, q1a, q2a;
reg   [7:0] q0m, q1m, q2m, q0d, q1d, q2d;
reg   [1:0] ds;                    // 0 read entry 0's byte, 1 take it, 2 write it back
reg   [7:0] rmw;

wire        pop    = ds == 2'd2 && c16_en;
wire  [7:0] merged = (rmw & ~q0m) | (q0d & q0m);

// the newest entry takes a cell of its own byte, unless it leaves on this clock
wire m2 = v2 && q2a == a_byte;
wire m1 = v1 && !v2 && q1a == a_byte;
wire m0 = v0 && !v1 && !pop && q0a == a_byte;

// the entries with this clock's cell in them, before the pop moves them down
reg         n0v, n1v, n2v, n3v;
reg   [7:0] n0m, n1m, n2m, n0d, n1d, n2d;
reg  [15:0] n0a, n1a, n2a;
always @* begin
	n0v = v0; n0a = q0a; n0m = q0m; n0d = q0d;
	n1v = v1; n1a = q1a; n1m = q1m; n1d = q1d;
	n2v = v2; n2a = q2a; n2m = q2m; n2d = q2d;
	n3v = 1'b0;
	if (a_we) begin
		if (m0)       begin n0m = q0m | a_1; n0d = (q0d & ~a_1) | (a_wbit ? a_1 : 8'd0); end
		else if (m1)  begin n1m = q1m | a_1; n1d = (q1d & ~a_1) | (a_wbit ? a_1 : 8'd0); end
		else if (m2)  begin n2m = q2m | a_1; n2d = (q2d & ~a_1) | (a_wbit ? a_1 : 8'd0); end
		else if (!v0) begin n0v = 1'b1; n0a = a_byte; n0m = a_1; n0d = a_wbit ? a_1 : 8'd0; end
		else if (!v1) begin n1v = 1'b1; n1a = a_byte; n1m = a_1; n1d = a_wbit ? a_1 : 8'd0; end
		else if (!v2) begin n2v = 1'b1; n2a = a_byte; n2m = a_1; n2d = a_wbit ? a_1 : 8'd0; end
		else n3v = 1'b1;           // full: a pop on this very clock makes room
	end
end

always @(posedge clk or negedge reset_n) begin
	if (!reset_n) begin
		v0 <= 1'b0; v1 <= 1'b0; v2 <= 1'b0; ds <= 2'd0; overflow <= 1'b0;
	end else begin
		if (pop) begin
			v0 <= n1v; v1 <= n2v; v2 <= n3v;
		end else begin
			v0 <= n0v; v1 <= n1v; v2 <= n2v;
			if (n3v) overflow <= 1'b1;
		end
		case (ds)
			2'd0:    if (c16_en && v0) ds <= 2'd1;
			2'd1:    ds <= 2'd2;
			default: if (c16_en) ds <= 2'd0;
		endcase
	end
end

always @(posedge clk) begin
	if (pop) begin
		q0a <= n1a; q0m <= n1m; q0d <= n1d;
		q1a <= n2a; q1m <= n2m; q1d <= n2d;
		q2a <= a_byte; q2m <= a_1; q2d <= a_wbit ? a_1 : 8'd0;
	end else begin
		q0a <= n0a; q0m <= n0m; q0d <= n0d;
		q1a <= n1a; q1m <= n1m; q1d <= n1d;
		q2a <= n2a; q2m <= n2m; q2d <= n2d;
	end
end

assign a_pend = a_we | v0;

// ---- port B's gathered byte
reg         gv;
reg  [15:0] ga;
reg   [7:0] gd;
wire        b_wr = gv && (b_we ? ga != b_byte : b_idle);

always @(posedge clk or negedge reset_n) begin
	if (!reset_n)  gv <= 1'b0;
	else if (b_we) gv <= 1'b1;
	else if (b_wr) gv <= 1'b0;
end
always @(posedge clk) if (b_we) begin
	ga <= b_byte;
	gd <= (gv && ga == b_byte) ? (gd & ~b_1) | (b_wbit ? b_1 : 8'd0) : (b_wbit ? b_1 : 8'd0);
end

// ---- the RAM
wire  [7:0] ram_qa, ram_qb;
wire [15:0] ra = c16_en ? q0a : a_byte;
wire [15:0] rb = b_wr ? ga : b_byte;

a5_tdp #(.ABITS(16), .BYTES(1), .BSIZE(8)) ram
(
	.clock(clk),
	.address_a(ra), .data_a(merged), .wren_a(pop),  .byteena_a(1'b1), .q_a(ram_qa),
	.address_b(rb), .data_b(gd),     .wren_b(b_wr), .byteena_b(1'b1), .q_b(ram_qb)
);

always @(posedge clk) if (ds == 2'd1) rmw <= ram_qa;

// ---- the reads. A cell not yet in the RAM, or arriving there on this clock, comes from where it waits.
reg         a_fresh, a_fwd, a_fbit, a_hold;
reg         b_fresh, b_fwd, b_fbit, b_hold;
reg   [2:0] a_ix, b_ix;

wire a2 = v2 && q2a == a_byte && |(q2m & a_1);
wire a1 = v1 && q1a == a_byte && |(q1m & a_1);
wire a0 = v0 && q0a == a_byte && |(q0m & a_1);
wire ag = gv && ga == a_byte;

wire b2 = v2 && q2a == b_byte && |(q2m & b_1);
wire b1 = v1 && q1a == b_byte && |(q1m & b_1);
wire b0 = v0 && q0a == b_byte && (pop || |(q0m & b_1));

always @(posedge clk) begin
	a_fresh <= !c16_en && !a_we;
	a_ix    <= a_addr[2:0];
	a_fwd   <= a2 | a1 | a0 | ag;
	a_fbit  <= a2 ? |(q2d & a_1) : a1 ? |(q1d & a_1) : a0 ? |(q0d & a_1) : |(gd & a_1);
	a_hold  <= a_bit;

	b_fresh <= !b_we && !b_wr;
	b_ix    <= b_addr[2:0];
	b_fwd   <= b2 | b1 | b0;
	b_fbit  <= b2 ? |(q2d & b_1) : b1 ? |(q1d & b_1) : pop ? |(merged & b_1) : |(q0d & b_1);
	b_hold  <= b_bit;
end

assign a_bit = !a_fresh ? a_hold : a_fwd ? a_fbit : ram_qa[a_ix];
assign b_bit = !b_fresh ? b_hold : b_fwd ? b_fbit : ram_qb[b_ix];

endmodule
