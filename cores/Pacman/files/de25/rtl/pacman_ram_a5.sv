// SPDX-License-Identifier: GPL-3.0-or-later
// The core's RAMs that have a clock enable, on M20K forms Quartus Prime Pro infers (de25/NOTES.md, "RAMs"). All on one clock.
`default_nettype none
// one write port, one read port with its own enable; rtl/dpram.vhd sets no mixed-port mode, so that answer is undefined there too
module pacman_sdp_a5 #(parameter AW = 8, parameter DW = 8) (
	input  wire          clock,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [DW-1:0] d,
	input  wire          re,
	input  wire [AW-1:0] ra,
	output reg  [DW-1:0] q
);
(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
always @(posedge clock) begin
	if (we) mem[wa] <= d;
	if (re) q <= mem[ra];
end
endmodule

// one port with an enable, reading its own new byte
module pacman_spe_a5 #(parameter AW = 8, parameter DW = 8) (
	input  wire          clock,
	input  wire          enable,
	input  wire          wren,
	input  wire [AW-1:0] address,
	input  wire [DW-1:0] data,
	output wire [DW-1:0] q
);
(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] rd, wd;
reg          own = 1'b0;
always @(posedge clock) if (enable) begin
	if (wren) mem[address] <= data;
	rd <= mem[address];
	own <= wren;
	wd <= data;
end
assign q = own ? wd : rd;
endmodule

// the program's RAM: port A plain, port B (the score system) with an enable, which a true dual-port M20K has not
module pacman_ram_a5 #(parameter AW = 8, parameter DW = 8) (
	input  wire          clock,
	input  wire          wren_a,
	input  wire [AW-1:0] address_a,
	input  wire [DW-1:0] data_a,
	output wire [DW-1:0] q_a,
	input  wire          enable_b,
	input  wire          wren_b,
	input  wire [AW-1:0] address_b,
	input  wire [DW-1:0] data_b,
	output wire [DW-1:0] q_b
);
wire [DW-1:0] qb;
a5_tdp #(.ABITS(AW), .BYTES(1), .BSIZE(DW)) ram (
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b & enable_b), .byteena_b(1'b1), .q_b(qb)
);
reg          took = 1'b0;
reg [DW-1:0] held = '0;
always @(posedge clock) begin took <= enable_b; held <= q_b; end
assign q_b = took ? qb : held;
endmodule
`default_nettype wire
