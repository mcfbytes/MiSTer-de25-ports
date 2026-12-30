// SPDX-License-Identifier: GPL-3.0-or-later
// A true dual-port RAM with lane writes for Agilex 5, which has none: one simple dual-port RAM that works in four
// slots for each clock of its two users (de25/NOTES.md, "RAMs").
`default_nettype none

// clk's users see: q one clock after the address, a port's own write read back as the new data, the other port's
// write of the same clock as the OLD data. If both write one lane at once, B's word stays.
// fclk is four times clk, edges aligned, from the same PLL. qb settles in the last quarter of clk's period.
module a5_slot_ram #(
	parameter integer AW = 11,      // rows
	parameter integer N  = 4,       // lanes in a row, each with its own write enable
	parameter integer W  = 2        // bits in a lane
) (
	input  wire             clk,
	input  wire             fclk,
	input  wire             slot1,  // high before fclk's first edge after clk's (a5_slot_phase)
	input  wire             slot2,
	input  wire             slot3,
	input  wire             slot4,
	input  wire    [AW-1:0] a_addr,
	input  wire     [N-1:0] a_we,
	input  wire   [N*W-1:0] a_d,
	output wire   [N*W-1:0] a_q,
	input  wire    [AW-1:0] b_addr,
	input  wire     [N-1:0] b_we,
	input  wire   [N*W-1:0] b_d,
	output wire   [N*W-1:0] b_q
);
// the users' request, held for clk's whole period
reg  [AW-1:0] aa, ba;
reg   [N-1:0] aw = '0, bw = '0;
reg [N*W-1:0] ad, bd;
reg           same;
always @(posedge clk) begin
	aa <= a_addr; aw <= a_we; ad <= a_d;
	ba <= b_addr; bw <= b_we; bd <= b_d;
	same <= a_addr == b_addr;
end

// slot 1 reads A's row, slot 2 reads B's, slot 3 writes A's, slot 4 writes B's: no read meets a write
(* ramstyle = "M20K, no_rw_check" *) reg [N*W-1:0] mem [0:(1<<AW)-1];
reg  [N*W-1:0] m, mq;
wire  [AW-1:0] ra = slot1 ? aa : ba;
wire  [AW-1:0] wa = slot3 ? aa : ba;
wire           we = (slot3 & |aw) | (slot4 & |bw);
reg  [N*W-1:0] wd, na, wa_row;
always @(posedge fclk) begin
	m  <= mem[ra];
	mq <= m;
	if (we) mem[wa] <= wd;
end

reg  [N*W-1:0] qa;
integer i;
always @* begin
	// A's row with its new lanes, in slot 3; B's row then starts from it if it is the same one
	for (i = 0; i < N; i = i + 1) begin
		na[i*W +: W] = aw[i] ? ad[i*W +: W] : mq[i*W +: W];
		wd[i*W +: W] = slot3 ? na[i*W +: W] : bw[i] ? bd[i*W +: W] : same ? wa_row[i*W +: W] : mq[i*W +: W];
	end
end
always @(posedge fclk) if (slot3) begin wa_row <= na; qa <= na; end

assign a_q = qa;
genvar g;
generate for (g = 0; g < N; g = g + 1) begin : g_q
	assign b_q[g*W +: W] = bw[g] ? bd[g*W +: W] : mq[g*W +: W];
end endgenerate
endmodule

// Which of fclk's four edges comes next, one bit each, from a flop that clk turns over.
module a5_slot_phase
(
	input  wire clk,
	input  wire fclk,
	output reg  slot1,
	output reg  slot2,
	output reg  slot3,
	output reg  slot4
);
reg t = 1'b0, t1 = 1'b0;
initial {slot1, slot2, slot3, slot4} = 4'b0000;
always @(posedge clk) t <= ~t;
always @(posedge fclk) begin
	t1    <= t;
	slot2 <= t ^ t1;    // the edge at which t ^ t1 is high is the first
	slot3 <= slot2;
	slot4 <= slot3;
	slot1 <= slot4;
end
endmodule

`default_nettype wire
