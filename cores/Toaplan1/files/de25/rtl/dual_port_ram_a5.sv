// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/mem/dual_port_ram.vhd (altsyncram, BIDIR_DUAL_PORT) on the framework's inferred a5_tdp, both ports on clock_a.
// Agilex 5 infers no such RAM with a live clock enable: a write is gated by it and q is held beside the RAM.
`default_nettype none
module a5_toaplan1_dpram #(
	parameter ABITS = 8,
	parameter DW    = 8
) (
	input  wire             clock,
	input  wire             cen_a,
	input  wire [ABITS-1:0] address_a,
	input  wire [DW-1:0]    data_a,
	input  wire             wren_a,
	output wire [DW-1:0]    q_a,
	input  wire             cen_b,
	input  wire [ABITS-1:0] address_b,
	input  wire [DW-1:0]    data_b,
	input  wire             wren_b,
	output wire [DW-1:0]    q_b
);

wire [DW-1:0] ra, rb;
reg  [DW-1:0] ha, hb;
reg           ea = 1'b0, eb = 1'b0;

a5_tdp #(.ABITS(ABITS), .BYTES(1), .BSIZE(DW)) ram (
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a & cen_a), .byteena_a(1'b1), .q_a(ra),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b & cen_b), .byteena_b(1'b1), .q_b(rb)
);

// the RAM's word is new after an enabled clock; else the word of the last enabled one is shown
assign q_a = ea ? ra : ha;
assign q_b = eb ? rb : hb;

always @(posedge clock) begin
	ea <= cen_a;
	eb <= cen_b;
	ha <= q_a;
	hb <= q_b;
end

endmodule
`default_nettype wire
