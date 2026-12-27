// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  cache_ram_a5.sv -- the core's block RAM wrappers for Agilex 5
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//============================================================================

`default_nettype none

// Takes the place of rtl/Mem/cache_ram.v: the same modules, parameters, ports and one-clock reads, inferred as M20K.
// A write reads its own new data, as the DE10's altsyncram does; the other port's write of that clock is not defined.

module cache_ram
#(
	parameter ADDR_WIDTH    = 7,
	parameter DATA_WIDTH    = 32,
	parameter MEM_INIT_FILE = " ",         // the DE10's .mif; SIM_INIT_FILE holds the same table
	parameter SIM_INIT_FILE = " ",
	parameter DEVICE_FAMILY = "Agilex 5"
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
	reg [DATA_WIDTH-1:0] raw_q = {DATA_WIDTH{1'b0}};
	reg [DATA_WIDTH-1:0] new_q = {DATA_WIDTH{1'b0}};
	reg                  wrote_q = 1'b0;

	generate
		if (SIM_INIT_FILE != " ") begin : init_file
			initial $readmemh(SIM_INIT_FILE, mem_q);
		end else begin : init_zero
			integer i;
			initial for (i = 0; i < NUM_WORDS; i = i + 1) mem_q[i] = {DATA_WIDTH{1'b0}};
		end
	endgenerate

	always @(posedge clk_i) begin
		if (wren_i) mem_q[addr_i] <= wdata_i;
		raw_q   <= mem_q[addr_i];
		wrote_q <= wren_i;
		new_q   <= wdata_i;
	end

	assign q_o = wrote_q ? new_q : raw_q;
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
	localparam NUM_WORDS = (1 << ADDR_WIDTH);

	(* ramstyle = "M20K, no_rw_check" *) reg [DATA_WIDTH-1:0] mem_q [0:NUM_WORDS-1];
	reg [DATA_WIDTH-1:0] raw_a_q = {DATA_WIDTH{1'b0}}, raw_b_q = {DATA_WIDTH{1'b0}};
	reg [DATA_WIDTH-1:0] new_a_q = {DATA_WIDTH{1'b0}}, new_b_q = {DATA_WIDTH{1'b0}};
	reg                  wrote_a_q = 1'b0, wrote_b_q = 1'b0;

	generate
		if (SIM_INIT_FILE != " ") begin : init_file
			initial $readmemh(SIM_INIT_FILE, mem_q);
		end else begin : init_zero
			integer i;
			initial for (i = 0; i < NUM_WORDS; i = i + 1) mem_q[i] = {DATA_WIDTH{1'b0}};
		end
	endgenerate

	always @(posedge clk_i) begin
		if (wren_a_i) mem_q[addr_a_i] <= wdata_a_i;
		raw_a_q   <= mem_q[addr_a_i];
		wrote_a_q <= wren_a_i;
		new_a_q   <= wdata_a_i;
	end

	always @(posedge clk_i) begin
		if (wren_b_i) mem_q[addr_b_i] <= wdata_b_i;
		raw_b_q   <= mem_q[addr_b_i];
		wrote_b_q <= wren_b_i;
		new_b_q   <= wdata_b_i;
	end

	assign q_a_o = wrote_a_q ? new_a_q : raw_a_q;
	assign q_b_o = wrote_b_q ? new_b_q : raw_b_q;
endmodule

`default_nettype wire
