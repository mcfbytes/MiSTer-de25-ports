// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/dpram.vhd in Verilog, for the benches' upstream core: two clocks, a port reads the new byte of its own write.
module dpram_de10 #(parameter dwidth = 8, parameter awidth = 10)
(
	input                   clk_a, we_a,
	input      [awidth-1:0] addr_a,
	input      [dwidth-1:0] d_a,
	output reg [dwidth-1:0] q_a,
	input                   clk_b, we_b,
	input      [awidth-1:0] addr_b,
	input      [dwidth-1:0] d_b,
	output reg [dwidth-1:0] q_b
);
reg [dwidth-1:0] ram [0:2**awidth-1];
integer i;
initial for (i = 0; i < 2**awidth; i = i + 1) ram[i] = 0;
always @(posedge clk_a) if (we_a) begin ram[addr_a] <= d_a; q_a <= d_a; end else q_a <= ram[addr_a];
always @(posedge clk_b) if (we_b) begin ram[addr_b] <= d_b; q_b <= d_b; end else q_b <= ram[addr_b];
endmodule

// the name upstream's Verilog instantiates, with its parameters in order
module dpram #(parameter dwidth = 8, parameter awidth = 10)
(
	input               clk_a, we_a,
	input  [awidth-1:0] addr_a,
	input  [dwidth-1:0] d_a,
	output [dwidth-1:0] q_a,
	input               clk_b, we_b,
	input  [awidth-1:0] addr_b,
	input  [dwidth-1:0] d_b,
	output [dwidth-1:0] q_b
);
dpram_de10 #(.dwidth(dwidth), .awidth(awidth)) u(clk_a, we_a, addr_a, d_a, q_a, clk_b, we_b, addr_b, d_b, q_b);
endmodule
