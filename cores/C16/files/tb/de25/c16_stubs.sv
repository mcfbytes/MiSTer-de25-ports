// SPDX-License-Identifier: GPL-3.0-or-later
// For tb/de25/c16_top.sh, the elaboration alone: Verilog shells of de25/rtl/c16_ram_a5.vhd's two entities, whose generics
// no GHDL netlist keeps, on the modules that file ends in. tb/de25/c16_vhdl.sh checks the VHDL itself.
module gen_dpram #(parameter integer addr_width_g = 8, data_width_g = 8)
(
	input  wire [addr_width_g-1:0] address_a, address_b,
	input  wire                    clock_a, clock_b,
	input  wire [data_width_g-1:0] data_a, data_b,
	input  wire                    enable_a, enable_b, wren_a, wren_b,
	output wire [data_width_g-1:0] q_a, q_b,
	input  wire                    cs_a, cs_b
);
wire unused = clock_b;
a5_dpram_dif #(addr_width_g, data_width_g, addr_width_g, data_width_g, " ") ram(.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .enable_a(enable_a), .wren_a(wren_a), .q_a(q_a), .cs_a(cs_a),
	.address_b(address_b), .data_b(data_b), .enable_b(enable_b), .wren_b(wren_b), .q_b(q_b), .cs_b(cs_b));
endmodule

module gen_rom #(parameter INIT_FILE = " ", parameter integer ADDR_WIDTH = 14, DATA_WIDTH = 8)
(
	input  wire                  wrclock,
	input  wire [ADDR_WIDTH-1:0] wraddress,
	input  wire [DATA_WIDTH-1:0] data,
	input  wire                  wren,
	input  wire                  rdclock,
	input  wire [ADDR_WIDTH-1:0] rdaddress,
	output wire [DATA_WIDTH-1:0] q,
	input  wire                  cs
);
a5_dpram_difclk #(ADDR_WIDTH, DATA_WIDTH, ADDR_WIDTH, DATA_WIDTH, INIT_FILE) ram(
	.clock0(wrclock), .address_a(wraddress), .data_a(data), .enable_a(1'b1), .wren_a(wren), .q_a(), .cs_a(1'b1),
	.clock1(rdclock), .address_b(rdaddress), .data_b({DATA_WIDTH{1'b0}}), .enable_b(1'b1), .wren_b(1'b0), .q_b(q), .cs_b(cs));
endmodule
