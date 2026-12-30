// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/mem/dual_port_ram.vhd for the simulators: its altsyncram, two ports on two clocks, new data on the port that writes, 0 at power-up.
module dual_port_ram #(parameter LEN = 8192, DATA_WIDTH = 8, CLOCK_ENABLE_A = "BYPASS", parameter AW = $clog2(LEN))
(
	input                       clocken_a,
	input                       clock_a, input [AW-1:0] address_a, input [DATA_WIDTH-1:0] data_a, output reg [DATA_WIDTH-1:0] q_a, input wren_a,
	input                       clock_b, input [AW-1:0] address_b, input [DATA_WIDTH-1:0] data_b, output reg [DATA_WIDTH-1:0] q_b, input wren_b
);
reg [DATA_WIDTH-1:0] mem [0:LEN-1];
integer i;
wire en_a = (CLOCK_ENABLE_A == "NORMAL") ? clocken_a : 1'b1;      // Time Soldiers' form of the file has this enable
initial begin q_a = 0; q_b = 0; for (i = 0; i < LEN; i = i + 1) mem[i] = 0; end
always @(posedge clock_a) if (en_a) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? data_a : mem[address_a]; end
always @(posedge clock_b) begin if (wren_b) mem[address_b] <= data_b; q_b <= wren_b ? data_b : mem[address_b]; end
endmodule
