// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/toaplan1_top.sh: the core PLL's two outputs, and stand-ins with the ports of the core's VHDL modules.
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk;
assign outclk_1 = ~refclk;
assign locked   = ~rst;
endmodule

// rtl/dual_port_ram_a5.vhd's entity, on the build's own RAM
module dual_port_ram #(parameter LEN = 8192, parameter DATA_WIDTH = 8) (
	input  wire                    clock_a, input wire cen_a = 1'b1,
	input  wire [$clog2(LEN)-1:0]  address_a, input wire [DATA_WIDTH-1:0] data_a = '0,
	output wire [DATA_WIDTH-1:0]   q_a, input wire wren_a = 1'b0,
	input  wire                    clock_b, input wire cen_b = 1'b1,
	input  wire [$clog2(LEN)-1:0]  address_b, input wire [DATA_WIDTH-1:0] data_b = '0,
	output wire [DATA_WIDTH-1:0]   q_b, input wire wren_b = 1'b0
);
a5_toaplan1_dpram #(.ABITS($clog2(LEN)), .DW(DATA_WIDTH)) ram(.clock(clock_a), .cen_a(cen_a), .address_a(address_a), .data_a(data_a),
	.wren_a(wren_a), .q_a(q_a), .cen_b(cen_b), .address_b(address_b), .data_b(data_b), .wren_b(wren_b), .q_b(q_b));
endmodule

module sdram #(parameter real CLK_FREQ = 70.0) (
	input wire reset, input wire sync, input wire clk, input wire [22:0] addr, input wire [31:0] data, input wire we, input wire req,
	output wire ack, output wire valid, output wire [31:0] q, output wire [12:0] sdram_a, output wire [1:0] sdram_ba,
	inout wire [15:0] sdram_dq, output wire sdram_cke, output wire sdram_cs_n, output wire sdram_ras_n, output wire sdram_cas_n,
	output wire sdram_we_n, output wire sdram_dqml, output wire sdram_dqmh
);
assign ack = req & ~reset & ~sync; assign valid = ack; assign q = data; assign sdram_a = addr[12:0]; assign sdram_ba = addr[14:13];
assign sdram_dq = we ? data[15:0] : 16'hzzzz; assign sdram_cke = clk; assign sdram_cs_n = ~req; assign sdram_ras_n = ~req;
assign sdram_cas_n = ~we; assign sdram_we_n = ~we; assign sdram_dqml = 1'b0; assign sdram_dqmh = 1'b0;
endmodule

module download_buffer #(parameter SIZE = 4) (
	input wire reset = 1'b0, input wire clk, input wire [7:0] din, output wire [SIZE*8-1:0] dout, input wire we, output wire valid
);
assign dout = {SIZE{din}}; assign valid = we & clk & ~reset;
endmodule

module segment #(parameter ROM_ADDR_WIDTH = 8, parameter ROM_DATA_WIDTH = 8, parameter ROM_OFFSET = 0) (
	input wire reset, input wire clk, input wire cs = 1'b1, input wire oe = 1'b1, output wire [22:0] ctrl_addr, output wire ctrl_req,
	output wire ctrl_hit, input wire ctrl_ack, input wire ctrl_valid, input wire [31:0] ctrl_data,
	input wire [ROM_ADDR_WIDTH-1:0] rom_addr, output wire [ROM_DATA_WIDTH-1:0] rom_data
);
assign ctrl_addr = 23'(rom_addr); assign ctrl_req = cs & oe & ~reset; assign ctrl_hit = ctrl_ack & clk; assign rom_data = ROM_DATA_WIDTH'(ctrl_data ^ {31'd0, ctrl_valid});
endmodule
