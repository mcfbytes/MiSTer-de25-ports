// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/dpram.vhd on M20K: both ports on clk_a, as the board has no true dual-port RAM on two clocks (de25/NOTES.md, "RAMs").
// late_b=1 (clk_b is clk_a inverted, both ports write): port b writes a clock later, which keeps the DE10's order.
`default_nettype none
module mcr_ram_a5 #(parameter aw = 10, parameter dw = 8, parameter late_b = 0)
(
	input  wire          clk_a,
	input  wire          we_a,
	input  wire [aw-1:0] addr_a,
	input  wire [dw-1:0] d_a,
	output wire [dw-1:0] q_a,
	input  wire          clk_b,     // not used: port b's signals change on the other edge and are taken on clk_a
	input  wire          we_b,
	input  wire [aw-1:0] addr_b,
	input  wire [dw-1:0] d_b,
	output wire [dw-1:0] q_b
);
wire          wb;
wire [aw-1:0] ab;
wire [dw-1:0] db, ra, rb;
wire          hit_a_now, hit_b_now;

a5_tdp #(.ABITS(aw), .BYTES(1), .BSIZE(dw)) ram (
	.clock(clk_a),
	.address_a(addr_a), .data_a(d_a), .wren_a(we_a), .byteena_a(1'b1), .q_a(ra),
	.address_b(ab), .data_b(db), .wren_b(wb & ~(we_a & (addr_a == ab))), .byteena_b(1'b1), .q_b(rb)
);

generate
if (late_b != 0) begin : g_late
	reg we_r = 1'b0;
	reg [aw-1:0] addr_r;
	reg [dw-1:0] d_r;
	always @(posedge clk_a) begin
		we_r <= we_b;
		addr_r <= addr_b;
		d_r <= d_b;
	end
	assign wb = we_r;
	assign ab = we_r ? addr_r : addr_b;
	assign db = d_r;
	// a port reading the word the other writes on this edge gets the new one, as it does on the DE10
	reg hit_a = 1'b0, hit_b = 1'b0;
	reg [dw-1:0] new_a, new_b;
	always @(posedge clk_a) begin
		hit_a <= wb & ~we_a & (addr_a == ab);
		hit_b <= we_a & (addr_a == ab);
		new_a <= d_a;
		new_b <= db;
	end
	assign q_a = hit_a ? new_b : ra;
	assign q_b = hit_b ? new_a : rb;
end else begin : g_plain
	assign wb = we_b;
	assign ab = addr_b;
	assign db = d_b;
	assign q_a = ra;
	assign q_b = rb;
end
endgenerate
endmodule
`default_nettype wire
