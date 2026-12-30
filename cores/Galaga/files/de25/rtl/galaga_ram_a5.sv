// SPDX-License-Identifier: GPL-3.0-or-later
// Galaga's two shared RAMs (tile RAM, work RAM 1) on one clock: Agilex 5 has no true dual-port RAM on two clocks.
// clock_b is clock_a inverted. Port B's request is taken on clock_b and done half a cycle later (de25/NOTES.md, "RAMs").
`default_nettype none
module galaga_ram_a5 #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clock_a,
	input  wire          wren_a,
	input  wire [AW-1:0] address_a,
	input  wire [DW-1:0] data_a,
	output wire [DW-1:0] q_a,
	input  wire          clock_b,
	input  wire          wren_b,
	input  wire [AW-1:0] address_b,
	input  wire [DW-1:0] data_b,
	output wire [DW-1:0] q_b
);

reg [AW-1:0] ad_r;
reg [DW-1:0] d_r;
reg          we_r = 1'b0;
always @(posedge clock_b) begin ad_r <= address_b; d_r <= data_b; we_r <= wren_b; end

wire same = address_a == ad_r;
wire we_b = we_r & ~(wren_a & same);   // port A writes after port B on the DE10: its byte stays

wire [DW-1:0] qa, qb;
a5_tdp #(.ABITS(AW), .BYTES(1), .BSIZE(DW)) ram (
	.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(qa),
	.address_b(ad_r), .data_b(d_r), .wren_b(we_b), .byteena_b(1'b1), .q_b(qb)
);

// the RAM's own answer across ports is undefined: each collision is answered here
reg          fwd_a = 1'b0, own_b = 1'b0, hold_b = 1'b0;
reg [DW-1:0] fwd_d, last_b;
always @(posedge clock_a) begin
	fwd_a  <= we_b & same;
	own_b  <= we_r;
	hold_b <= ~we_r & wren_a & same;
	fwd_d  <= d_r;
end
always @(posedge clock_b) last_b <= q_b;

assign q_a = fwd_a ? fwd_d : qa;
assign q_b = own_b ? fwd_d : hold_b ? last_b : qb;

endmodule
`default_nettype wire
