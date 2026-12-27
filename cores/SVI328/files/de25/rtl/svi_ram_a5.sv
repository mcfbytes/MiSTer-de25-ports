// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/bram.vhd's spram on the DE25-Nano, as Svi328.sv uses it (#(14) VRAM, #(18) CPU memory).
// The framework's block gives an undefined word during a write; the bypass gives the DE10's new data.
module spram #(
	parameter addr_width = 8,
	parameter data_width = 8
) (
	input  wire                  clock,
	input  wire [addr_width-1:0] address,
	input  wire [data_width-1:0] data,
	input  wire                  wren,
	output wire [data_width-1:0] q
);

wire [data_width-1:0] q0;
reg                   wr_q = 1'b0;
reg  [data_width-1:0] data_q;

always @(posedge clock) begin
	wr_q   <= wren;
	data_q <= data;
end
assign q = wr_q ? data_q : q0;

a5_spram_sz #(.addr_width(addr_width), .data_width(data_width)) ram
(
	.clock(clock), .address(address), .data(data), .enable(1'b1), .wren(wren), .q(q0), .cs(1'b1)
);

endmodule
