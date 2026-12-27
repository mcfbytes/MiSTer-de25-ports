// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  cart_ram_tdp_a5.sv -- the shared cartridge RAM on one clock (Agilex 5)
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

`default_nettype none

// The place of clk_arm's cycle in the clk_sys period, as rtl/cart_ram_tdp.sv counts it: phase 4 ends on the edge the
// two clocks share.
module a78_arm_phase
(
	input  wire       clk_sys,
	input  wire       clk_arm,
	output reg  [2:0] phase
);
	reg sys_toggle = 1'b0, toggle_arm = 1'b0, toggle_arm_d = 1'b0;
	initial phase = 3'd0;

	always @(posedge clk_sys) sys_toggle <= ~sys_toggle;

	always @(posedge clk_arm) begin
		toggle_arm   <= sys_toggle;
		toggle_arm_d <= toggle_arm;
		if (toggle_arm != toggle_arm_d) phase <= 3'd2;
		else phase <= (phase == 3'd4) ? 3'd0 : phase + 3'd1;
	end
endmodule

// rtl/cart_ram_tdp.sv with both ports on clk_arm: the mapper's request is registered one clk_arm before the shared edge
// and the RAM takes it on that edge, so clk_sys sees each byte in the same period as on the DE10 (de25/NOTES.md, "Memories").
module cart_ram_tdp
(
	input  wire        clk_sys,
	input  wire        mapper_en,
	input  wire        mapper_write,
	input  wire [16:0] mapper_addr,
	input  wire  [7:0] mapper_wdata,
	output wire  [7:0] mapper_rdata,

	input  wire        clk_arm,
	input  wire        arm_en,
	input  wire        arm_write,
	input  wire [14:0] arm_addr,
	input  wire [31:0] arm_wdata,
	input  wire  [3:0] arm_wstrb,
	output wire [31:0] arm_rdata,
	output wire        arm_accepted,
	output wire [31:0] mapper_word_rdata
);
	wire [2:0] phase;
	a78_arm_phase arm_phase(.clk_sys(clk_sys), .clk_arm(clk_arm), .phase(phase));

	wire mapper_edge = phase == 3'd4;
	wire arm_allow = arm_en && !mapper_edge;

	(* preserve *) reg [14:0] xs_addr;
	(* preserve *) reg  [3:0] xs_wren;
	(* preserve *) reg  [7:0] xs_wdata;
	always @(posedge clk_arm) if (phase == 3'd3) begin
		xs_addr  <= mapper_addr[16:2];
		xs_wdata <= mapper_wdata;
		xs_wren  <= {4{mapper_en && mapper_write}} & (4'd1 << mapper_addr[1:0]);
	end

	reg [1:0] mapper_read_lane;
	always @(posedge clk_sys) if (mapper_en) mapper_read_lane <= mapper_addr[1:0];

	// the word read, held for the rest of the clk_sys period in registers the timing constraints can name
	wire [31:0] ram_q;
	(* preserve *) reg [31:0] xs_q = 32'd0;
	always @(posedge clk_arm) if (phase == 3'd0) xs_q <= ram_q;
	assign mapper_word_rdata = xs_q;
	assign mapper_rdata = xs_q[mapper_read_lane*8 +: 8];
	assign arm_accepted = arm_allow;

	genvar lane;
	generate
		for (lane = 0; lane < 4; lane = lane + 1) begin : ram_lane
			cache_ram_tdp_ce #(.ADDR_WIDTH(15), .DATA_WIDTH(8)) lane_ram (
				.clk_i     (clk_arm),
				.ce_a_i    (mapper_edge),
				.addr_a_i  (xs_addr),
				.wren_a_i  (xs_wren[lane]),
				.wdata_a_i (xs_wdata),
				.q_a_o     (ram_q[lane*8 +: 8]),
				.ce_b_i    (1'b1),
				.addr_b_i  (arm_addr),
				.wren_b_i  (arm_allow && arm_write && arm_wstrb[lane]),
				.wdata_b_i (arm_wdata[lane*8 +: 8]),
				.q_b_o     (arm_rdata[lane*8 +: 8])
			);
		end
	endgenerate
endmodule

// A BUS/CDF stream table for rtl/arm_mapper_tables.sv: 64 words, the clk_sys port handled as cart_ram_tdp's above.
module a78_stream_table
(
	input  wire        clk_arm,
	input  wire  [2:0] phase,
	input  wire  [5:0] sys_addr,
	input  wire        sys_write,
	input  wire [31:0] sys_wdata,
	output wire [31:0] sys_q,
	input  wire  [5:0] arm_addr,
	input  wire        arm_write,
	input  wire  [3:0] arm_wstrb,
	input  wire [31:0] arm_wdata
);
	(* preserve *) reg  [5:0] xs_addr;
	(* preserve *) reg        xs_wren;
	(* preserve *) reg [31:0] xs_wdata;
	always @(posedge clk_arm) if (phase == 3'd3) begin
		xs_addr  <= sys_addr;
		xs_wren  <= sys_write;
		xs_wdata <= sys_wdata;
	end

	wire [31:0] ram_q;
	(* preserve *) reg [31:0] xs_q = 32'd0;
	always @(posedge clk_arm) if (phase == 3'd0) xs_q <= ram_q;
	assign sys_q = xs_q;

	genvar lane;
	generate
		for (lane = 0; lane < 4; lane = lane + 1) begin : ram_lane
			cache_ram_tdp_ce #(.ADDR_WIDTH(6), .DATA_WIDTH(8)) lane_ram (
				.clk_i     (clk_arm),
				.ce_a_i    (phase == 3'd4),
				.addr_a_i  (xs_addr),
				.wren_a_i  (xs_wren),
				.wdata_a_i (xs_wdata[lane*8 +: 8]),
				.q_a_o     (ram_q[lane*8 +: 8]),
				.ce_b_i    (1'b1),
				.addr_b_i  (arm_addr),
				.wren_b_i  (arm_write && arm_wstrb[lane]),
				.wdata_b_i (arm_wdata[lane*8 +: 8]),
				.q_b_o     ()
			);
		end
	endgenerate
endmodule

`default_nettype wire
