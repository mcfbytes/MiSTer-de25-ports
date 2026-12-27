// SPDX-License-Identifier: GPL-3.0-or-later
// Bench stand-ins for what the core's elaboration and simulation have no source for: the core's IOPLL (de25/core_mhz)
// and the VHDL entity dpram_difclk, whose two shapes instantiate the same SystemVerilog RAMs as tgfx_ram_a5.vhd.
`timescale 1ns/1ps

module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire outclk_2,
	output wire locked);
`ifdef TGFX_LINT
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign outclk_2 = refclk & ~rst;
assign locked   = ~rst;
`else
reg c0 = 0, c1 = 0, c2 = 0, l = 0;
assign {outclk_0, outclk_1, outclk_2, locked} = {c0, c1, c2, l};
initial begin @(negedge rst); #1000; l = 1; end
initial begin @(negedge rst); #20; forever begin c0 = 1; c1 = ~c1; #5.820; c0 = 0; #5.820; end end
initial begin @(negedge rst); #26.747; forever begin c2 = 1; #5.820; c2 = 0; #5.820; end end
`endif
endmodule

module dpram_difclk #(parameter addr_width_a = 8, data_width_a = 8, addr_width_b = 8, data_width_b = 8) (
	input  wire clock0, input wire clock1,
	input  wire [addr_width_a-1:0] address_a, input wire [data_width_a-1:0] data_a, input wire wren_a, output wire [data_width_a-1:0] q_a,
	input  wire [addr_width_b-1:0] address_b, input wire [data_width_b-1:0] data_b, input wire wren_b, output wire [data_width_b-1:0] q_b
);
generate
if (data_width_a == 1) begin : g_mb
	tgfx_a5_bit #(.WAW(addr_width_b)) ram(.clk(clock0), .addr_a(address_a), .d_a(data_a), .we_a(wren_a), .q_a(q_a),
		.addr_b(address_b), .d_b(data_b), .we_b(wren_b), .q_b(q_b));
end
else begin : g_br
	tgfx_a5_lanes #(.NAW(addr_width_a), .NDW(data_width_a), .WAW(addr_width_b), .WDW(data_width_b)) ram(.clk(clock0),
		.addr_a(address_a), .d_a(data_a), .we_a(wren_a), .q_a(q_a), .addr_b(address_b), .d_b(data_b), .we_b(wren_b), .q_b(q_b));
end
endgenerate
endmodule
