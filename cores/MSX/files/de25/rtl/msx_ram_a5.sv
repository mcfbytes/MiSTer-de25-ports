// SPDX-License-Identifier: GPL-3.0-or-later
// The core's block RAM modules on the DE25-Nano, in place of rtl/peripheral/bram.vhd (altsyncram, Cyclone V only): the same
// names, parameters and ports, on the M20K forms of de25/rtl/ram_a5.sv. The core never connects enable_* and cs_*, so a
// connection to one of them is an error here and not a silent change.

`default_nettype none

// One port. The Cyclone V RAM gives the written data on the clock after a write; Agilex 5 leaves it undefined, so a copy of
// that data goes out instead. mem_init_file is a .mif found from the project root.
module spram #(
	parameter addr_width    = 8,
	parameter data_width    = 8,
	parameter mem_init_file = " ",
	parameter mem_name      = "MEM"
) (
	input  wire                  clock,
	input  wire [addr_width-1:0] address,
	input  wire [data_width-1:0] data,
	input  wire                  wren,
	output wire [data_width-1:0] q
);

reg                   wr_q = 1'b0;
reg  [data_width-1:0] data_q;
wire [data_width-1:0] ram_q;
always @(posedge clock) begin
	wr_q   <= wren;
	data_q <= data;
end
assign q = wr_q ? data_q : ram_q;

a5_spram_sz #(.addr_width(addr_width), .data_width(data_width), .numwords(2**addr_width), .mem_init_file(mem_init_file), .mem_name(mem_name)) ram (
	.clock(clock), .address(address), .data(data), .enable(1'b1), .wren(wren), .q(ram_q), .cs(1'b1)
);

endmodule


// Two ports that both read and write, one clock, no contents. Each port gives the new data of its own write, as on the DE10.
// A byte that one port writes while the other reads it is undefined on both boards (altsyncram's mixed ports: DONT_CARE).
module dpram #(
	parameter addr_width    = 8,
	parameter data_width    = 8,
	parameter mem_init_file = " ",
	parameter mem_name      = "MEM"
) (
	input  wire                  clock,
	input  wire [addr_width-1:0] address_a,
	input  wire [data_width-1:0] data_a,
	input  wire                  wren_a,
	output wire [data_width-1:0] q_a,
	input  wire [addr_width-1:0] address_b,
	input  wire [data_width-1:0] data_b,
	input  wire                  wren_b,
	output wire [data_width-1:0] q_b
);

a5_dpram_dif #(.addr_width_a(addr_width), .data_width_a(data_width), .addr_width_b(addr_width), .data_width_b(data_width), .mem_init_file(mem_init_file)) ram (
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .enable_a(1'b1), .wren_a(wren_a), .q_a(q_a), .cs_a(1'b1),
	.address_b(address_b), .data_b(data_b), .enable_b(1'b1), .wren_b(wren_b), .q_b(q_b), .cs_b(1'b1)
);

endmodule

`default_nettype wire
