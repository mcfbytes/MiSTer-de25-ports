// SPDX-License-Identifier: GPL-3.0-or-later
// The core's block RAMs on Agilex 5, in place of altsyncram (de25/NOTES.md, "RAMs"). Every port is on one clock.
// A read is taken only with its enable, and q stays until the next one, as with altsyncram's rden.
`default_nettype none

// One write port with byte lanes, one read port. A read of the word being written gives the old word.
module a5_toaplan_sdp #(
	parameter AW    = 8,
	parameter LANES = 1
) (
	input  wire               clk,
	input  wire [LANES-1:0]   we,
	input  wire [AW-1:0]      wa,
	input  wire [LANES*8-1:0] wd,
	input  wire               re,
	input  wire [AW-1:0]      ra,
	output wire [LANES*8-1:0] q
);
genvar i;
generate for (i = 0; i < LANES; i = i + 1) begin : lane
	(* ramstyle = "M20K" *) reg [7:0] mem [0:2**AW-1];
	reg [7:0] r;
	always @(posedge clk) begin
		if (we[i]) mem[wa] <= wd[i*8 +: 8];
		if (re) r <= mem[ra];
	end
	assign q[i*8 +: 8] = r;
end endgenerate
endmodule

// Two ports that both read and write, on the framework's a5_tdp, one RAM a lane. Agilex 5 has no such RAM with a live
// clock enable, so q is held in a register beside it. One port's read of the word the other writes is not defined.
module a5_toaplan_tdp #(
	parameter AW    = 8,
	parameter LANES = 1
) (
	input  wire               clk,
	input  wire [LANES-1:0]   we_a, we_b,
	input  wire               re_a, re_b,
	input  wire [AW-1:0]      addr_a, addr_b,
	input  wire [LANES*8-1:0] wd_a, wd_b,
	output wire [LANES*8-1:0] q_a, q_b
);
wire [LANES*8-1:0] ra, rb;
reg  [LANES*8-1:0] ha, hb;
reg                ea = 1'b0, eb = 1'b0;
genvar i;
generate for (i = 0; i < LANES; i = i + 1) begin : lane
	a5_tdp #(.ABITS(AW), .BYTES(1), .BSIZE(8)) ram (
		.clock(clk),
		.address_a(addr_a), .data_a(wd_a[i*8 +: 8]), .wren_a(we_a[i]), .byteena_a(1'b1), .q_a(ra[i*8 +: 8]),
		.address_b(addr_b), .data_b(wd_b[i*8 +: 8]), .wren_b(we_b[i]), .byteena_b(1'b1), .q_b(rb[i*8 +: 8])
	);
end endgenerate
assign q_a = ea ? ra : ha;
assign q_b = eb ? rb : hb;
always @(posedge clk) begin
	ea <= re_a;
	eb <= re_b;
	ha <= q_a;
	hb <= q_b;
end
endmodule
`default_nettype wire
