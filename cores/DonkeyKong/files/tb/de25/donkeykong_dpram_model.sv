// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/dpram.vhd as the DE10 builds it (a written model of its altsyncram, not Intel's). QD delays the outputs, for the
// lockstep bench: the data comes after a clock that a register of the same edge made.
`default_nettype none
module dpram #(parameter addr_width_g = 8, parameter data_width_g = 8) (
	input  wire [addr_width_g-1:0] address_a,
	input  wire [addr_width_g-1:0] address_b = '0,
	input  wire                    clock_a,
	input  wire                    clock_b,
	input  wire [data_width_g-1:0] data_a = '0,
	input  wire [data_width_g-1:0] data_b = '0,
	input  wire                    enable_a = 1'b1,
	input  wire                    enable_b = 1'b1,
	input  wire                    wren_a = 1'b0,
	input  wire                    wren_b = 1'b0,
	output reg  [data_width_g-1:0] q_a,
	output reg  [data_width_g-1:0] q_b
);
reg [data_width_g-1:0] mem [0:2**addr_width_g-1];
initial begin for (int i = 0; i < 2**addr_width_g; i++) mem[i] = '0; q_a = '0; q_b = '0; end
`ifdef QD
`define D #`QD
`else
`define D
`endif
always @(posedge clock_a) if (enable_a) begin
	if (wren_a) begin mem[address_a] <= data_a; q_a <= `D data_a; end
	else q_a <= `D mem[address_a];
end
always @(posedge clock_b) if (enable_b) begin
	if (wren_b) begin mem[address_b] <= data_b; q_b <= `D data_b; end
	else q_b <= `D mem[address_b];
end
endmodule
`default_nettype wire
