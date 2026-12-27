// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  cache_ram_a5.sv -- the core's block RAM wrappers for Agilex 5
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

`default_nettype none

// Takes the place of rtl/cache_ram.v and rtl/dpram.vhd: the same modules, ports and one-clock reads, inferred as M20K.
// An M20K has one clock in true dual-port mode, so the two-clock forms are gone (de25/NOTES.md, "Memories").

module cache_ram
#(
	parameter ADDR_WIDTH    = 7,
	parameter DATA_WIDTH    = 32,
	parameter MEM_INIT_FILE = " ",
	parameter SIM_INIT_FILE = " ",
	parameter DEVICE_FAMILY = "Agilex 5",
	parameter LPM_HINT      = "ENABLE_RUNTIME_MOD=NO"
)
(
	input  wire                  clk_i,
	input  wire [ADDR_WIDTH-1:0] addr_i,
	input  wire                  wren_i,
	input  wire [DATA_WIDTH-1:0] wdata_i,
	output wire [DATA_WIDTH-1:0] q_o
);
	localparam NUM_WORDS = (1 << ADDR_WIDTH);

	(* ramstyle = "M20K, no_rw_check" *) reg [DATA_WIDTH-1:0] mem_q [0:NUM_WORDS-1];
	reg [DATA_WIDTH-1:0] q_out;

	generate
		if (SIM_INIT_FILE != " ") begin : init_file
			initial $readmemh(SIM_INIT_FILE, mem_q);
		end else begin : init_zero
			integer i;
			initial for (i = 0; i < NUM_WORDS; i = i + 1) mem_q[i] = {DATA_WIDTH{1'b0}};
		end
	endgenerate

	always @(posedge clk_i) begin
		if (wren_i) begin
			mem_q[addr_i] <= wdata_i;
			q_out <= wdata_i;
		end else
			q_out <= mem_q[addr_i];
	end

	assign q_o = q_out;
endmodule

// Two read/write ports on one clock. ce gates the write alone, and q is for the clock after ce: its users take it there.
// With an enable on the read as well, Quartus Prime Pro makes registers of the array (Info 276007).
module cache_ram_tdp_ce
#(
	parameter ADDR_WIDTH    = 7,
	parameter DATA_WIDTH    = 8,
	parameter SIM_INIT_FILE = " "
)
(
	input  wire                  clk_i,
	input  wire                  ce_a_i,
	input  wire [ADDR_WIDTH-1:0] addr_a_i,
	input  wire                  wren_a_i,
	input  wire [DATA_WIDTH-1:0] wdata_a_i,
	output wire [DATA_WIDTH-1:0] q_a_o,
	input  wire                  ce_b_i,
	input  wire [ADDR_WIDTH-1:0] addr_b_i,
	input  wire                  wren_b_i,
	input  wire [DATA_WIDTH-1:0] wdata_b_i,
	output wire [DATA_WIDTH-1:0] q_b_o
);
	localparam NUM_WORDS = (1 << ADDR_WIDTH);

	(* ramstyle = "M20K, no_rw_check" *) reg [DATA_WIDTH-1:0] mem_q [0:NUM_WORDS-1];
	reg [DATA_WIDTH-1:0] q_a_out, q_b_out;

	generate
		if (SIM_INIT_FILE != " ") begin : init_file
			initial $readmemh(SIM_INIT_FILE, mem_q);
		end else begin : init_zero
			integer i;
			initial for (i = 0; i < NUM_WORDS; i = i + 1) mem_q[i] = {DATA_WIDTH{1'b0}};
		end
	endgenerate

	always @(posedge clk_i) begin
		if (ce_a_i && wren_a_i) begin
			mem_q[addr_a_i] <= wdata_a_i;
			q_a_out <= wdata_a_i;
		end else
			q_a_out <= mem_q[addr_a_i];
	end

	always @(posedge clk_i) begin
		if (ce_b_i && wren_b_i) begin
			mem_q[addr_b_i] <= wdata_b_i;
			q_b_out <= wdata_b_i;
		end else
			q_b_out <= mem_q[addr_b_i];
	end

	assign q_a_o = q_a_out;
	assign q_b_o = q_b_out;
endmodule

module cache_ram_dp
#(
	parameter ADDR_WIDTH    = 7,
	parameter DATA_WIDTH    = 32,
	parameter MEM_INIT_FILE = " ",
	parameter DEVICE_FAMILY = "Agilex 5",
	parameter SIM_INIT_FILE = " "
)
(
	input  wire                  clk_i,
	input  wire [ADDR_WIDTH-1:0] addr_a_i,
	input  wire                  wren_a_i,
	input  wire [DATA_WIDTH-1:0] wdata_a_i,
	output wire [DATA_WIDTH-1:0] q_a_o,
	input  wire [ADDR_WIDTH-1:0] addr_b_i,
	input  wire                  wren_b_i,
	input  wire [DATA_WIDTH-1:0] wdata_b_i,
	output wire [DATA_WIDTH-1:0] q_b_o
);
	cache_ram_tdp_ce #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH), .SIM_INIT_FILE(SIM_INIT_FILE)) u_ram (
		.clk_i(clk_i),
		.ce_a_i(1'b1), .addr_a_i(addr_a_i), .wren_a_i(wren_a_i), .wdata_a_i(wdata_a_i), .q_a_o(q_a_o),
		.ce_b_i(1'b1), .addr_b_i(addr_b_i), .wren_b_i(wren_b_i), .wdata_b_i(wdata_b_i), .q_b_o(q_b_o)
	);
endmodule

// One port with byte enables, a byte lane per RAM (the BupChip's private RAM).
module cache_ram_be
#(
	parameter ADDR_WIDTH = 6,
	parameter DATA_WIDTH = 32
)
(
	input  wire                      clk_i,
	input  wire [ADDR_WIDTH-1:0]     addr_i,
	input  wire                      wren_i,
	input  wire [(DATA_WIDTH/8)-1:0] byteena_i,
	input  wire [DATA_WIDTH-1:0]     wdata_i,
	output wire [DATA_WIDTH-1:0]     q_o
);
	genvar b;
	generate
		for (b = 0; b < DATA_WIDTH/8; b = b + 1) begin : lane
			cache_ram #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(8)) u_ram (
				.clk_i(clk_i), .addr_i(addr_i), .wren_i(wren_i & byteena_i[b]),
				.wdata_i(wdata_i[b*8 +: 8]), .q_o(q_o[b*8 +: 8])
			);
		end
	endgenerate
endmodule

// rtl/dpram.vhd's ports; both of its users give the two ports one clock, so clock_b is not used.
module dpram
#(
	parameter widthad_a = 8,
	parameter width_a   = 8
)
(
	input  wire                   clock_a,
	input  wire [widthad_a-1:0]   address_a,
	input  wire [width_a-1:0]     data_a,
	input  wire                   wren_a,
	input  tri1 [(width_a/8)-1:0] byteena_a,
	output wire [width_a-1:0]     q_a,
	input  wire                   clock_b,
	input  wire [widthad_a-1:0]   address_b,
	input  wire [width_a-1:0]     data_b,
	input  wire                   wren_b,
	input  tri1 [(width_a/8)-1:0] byteena_b,
	output wire [width_a-1:0]     q_b
);
	genvar b;
	generate
		for (b = 0; b < width_a/8; b = b + 1) begin : lane
			cache_ram_tdp_ce #(.ADDR_WIDTH(widthad_a), .DATA_WIDTH(8)) u_ram (
				.clk_i(clock_a),
				.ce_a_i(1'b1), .addr_a_i(address_a), .wren_a_i(wren_a & byteena_a[b]),
				.wdata_a_i(data_a[b*8 +: 8]), .q_a_o(q_a[b*8 +: 8]),
				.ce_b_i(1'b1), .addr_b_i(address_b), .wren_b_i(wren_b & byteena_b[b]),
				.wdata_b_i(data_b[b*8 +: 8]), .q_b_o(q_b[b*8 +: 8])
			);
		end
	endgenerate
endmodule

`default_nettype wire
