// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sdram_a5.sv -- the Virtual Boy core's SDRAM controller for the DE25-Nano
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

`timescale 1ns/1ps
`default_nettype none

// rtl/Mem/sdram.sv for the DE25-Nano's 1.8 V chip: the same client contract and state machine, clock for clock. What
// is new is the pins' registers, the forwarded clock and the start-up refreshes (de25/NOTES.md, "SDRAM").
module sdram #(
	parameter int unsigned CLK_FREQ_HZ = 80_000_000,
	parameter int unsigned SDRAM_TIMING_GRADE = 7,        // these three describe the DE10's module and input cell
	parameter int unsigned DQ_CAPTURE_PIPELINE = 2,
	parameter bit DQ_CAPTURE_RISING = 1'b0
) (
	input  wire        clk,
	input  wire        clk_pin,          // the SDRAM clock itself: clk at the phase in de25/core_mhz
	input  wire        reset,            // synchronous to clk

	input  wire        refresh,

	input  wire        p0_req,
	input  wire        p0_we,
	input  wire [25:0] p0_addr,
	input  wire [15:0] p0_din,
	input  wire [1:0]  p0_be,
	output logic [15:0] p0_dout = 16'd0,
	output wire        p0_busy,
	output logic       p0_ready = 1'b1,

	input  wire        p1_req,
	input  wire        p1_we,
	input  wire [25:0] p1_addr,
	input  wire [15:0] p1_din,
	input  wire [1:0]  p1_be,
	output logic [15:0] p1_dout = 16'd0,
	output wire        p1_busy,
	output logic       p1_ready = 1'b1,

	input  wire        p2_req,
	input  wire        p2_we,
	input  wire [25:0] p2_addr,
	input  wire [15:0] p2_din,
	input  wire [1:0]  p2_be,
	output logic [15:0] p2_dout = 16'd0,
	output wire        p2_busy,
	output logic       p2_ready = 1'b1,

	output wire        init_done,
	output wire        idle,

	output wire        SDRAM_CLK,
	output logic       SDRAM_CKE = 1'b0,
	output logic [12:0] SDRAM_A = 13'd0,
	output logic [1:0] SDRAM_BA = 2'd0,
	inout  wire [15:0] SDRAM_DQ,
	output wire        SDRAM_DQML,
	output wire        SDRAM_DQMH,
	output wire        SDRAM_nCS,
	output logic       SDRAM_nCAS = 1'b1,
	output logic       SDRAM_nRAS = 1'b1,
	output logic       SDRAM_nWE = 1'b1
);

	// {nRAS, nCAS, nWE}
	localparam logic [2:0] CMD_NOP          = 3'b111;
	localparam logic [2:0] CMD_ACTIVE       = 3'b011;
	localparam logic [2:0] CMD_READ         = 3'b101;
	localparam logic [2:0] CMD_WRITE        = 3'b100;
	localparam logic [2:0] CMD_PRECHARGE    = 3'b010;
	localparam logic [2:0] CMD_AUTO_REFRESH = 3'b001;
	localparam logic [2:0] CMD_LOAD_MODE    = 3'b000;

	// Single writes, CL2, sequential, burst 1.
	localparam logic [12:0] MODE_REG = {3'b000, 1'b1, 2'b00, 3'd2, 1'b0, 3'b000};

	// Clocks of 12.5 ns, less one: the DE10's counts, which are 25 ns tRCD (chip 18), 25 ns tRP (18), 87.5 ns tRC (60)
	// and 87.5 ns from a refresh to the next command (80). W_RFC_INIT is one more: no ST_IDLE clock follows it.
	localparam logic [15:0] T_POWER_WAIT = 16'd16000;
	localparam logic [4:0]  W_RCD      = 5'd1;
	localparam logic [4:0]  W_RP       = 5'd1;
	localparam logic [4:0]  W_RFC      = 5'd5;
	localparam logic [4:0]  W_RFC_INIT = 5'd6;
	localparam logic [4:0]  W_MRD      = 5'd1;
	localparam logic [4:0]  W_CAS      = 5'd3;
	localparam logic [4:0]  W_GAP      = 5'd6;

	generate
		if (CLK_FREQ_HZ != 80_000_000) begin : g_bad
			vb_sdram_a5_is_for_80_mhz clock_guard();
		end
	endgenerate

	typedef enum logic [3:0] {
		ST_POWER_WAIT,
		ST_NOP_WAIT,
		ST_INIT_TRP,
		ST_INIT_RFC,
		ST_INIT_MRD,
		ST_IDLE,
		ST_RCD,
		ST_READ_WAIT,
		ST_REFRESH_WAIT
	} state_e;

	state_e state_q = ST_POWER_WAIT;
	logic init_done_q = 1'b0;
	logic [15:0] init_wait_q = T_POWER_WAIT - 16'd1;
	logic [2:0] init_ref_q = 3'd7;       // start-up refreshes still to come after the one in progress
	logic [4:0] wait_q = 5'd0;
	logic wait_zero_q = 1'b1;
	logic [4:0] gap_q = 5'd0;            // ACTIVE to the next ACTIVE or REFRESH
	logic gap_zero_q = 1'b1;

	logic [1:0] active_port_q = 2'd0;
	logic active_we_q = 1'b0;
	logic [9:0] active_col_q = 10'd0;
	logic [1:0] active_ba_q = 2'd0;
	logic [15:0] active_din_q = 16'd0;
	logic [1:0] active_be_q = 2'b00;

	logic p0_busy_q = 1'b1;
	logic p1_busy_q = 1'b1;
	logic p2_busy_q = 1'b1;

	logic [2:0] refresh_debt_q = 3'd0;
	logic refresh_old_q = 1'b0;

	logic [15:0] dq_in_q = 16'd0;
	logic [15:0] dq_out_q = 16'd0;
	logic dq_oe_q = 1'b0;

	wire slot_free = init_done_q && (state_q == ST_IDLE) && gap_zero_q;
	wire refresh_owed = refresh_debt_q != 3'd0;
	wire p0_accept_i = slot_free && !p0_busy_q;
	wire p1_accept_i = slot_free && !p1_busy_q && !p0_req;
	wire p2_accept_i = slot_free && !p2_busy_q && !p0_req && !p1_req && !refresh_owed;
	wire p0_take = p0_req && p0_accept_i;
	wire p1_take = p1_req && p1_accept_i;
	wire p2_take = p2_req && p2_accept_i;
	wire any_take = p0_take || p1_take || p2_take;
	wire refresh_take = slot_free && refresh_owed && !p0_req && !p1_req;
	wire refresh_edge = refresh && !refresh_old_q;

	wire [25:0] take_addr = p0_req ? p0_addr : p1_req ? p1_addr : p2_addr;

	assign p0_busy = p0_busy_q || !p0_accept_i;
	assign p1_busy = p1_busy_q || !p1_accept_i;
	assign p2_busy = p2_busy_q || !p2_accept_i;
	assign init_done = init_done_q;
	assign idle = slot_free && !refresh_owed;

	assign SDRAM_nCS = 1'b0;
	assign SDRAM_DQML = SDRAM_A[11];
	assign SDRAM_DQMH = SDRAM_A[12];
	assign SDRAM_DQ = dq_oe_q ? dq_out_q : 16'hZZZZ;

	de25_sdram_clk sdramclk(.clk(clk_pin), .SDRAM_CLK(SDRAM_CLK));

	// The pins' registers: loaded every clock, no reset and no enable, so each can sit in its I/O cell.
	always_ff @(posedge clk) begin
		dq_in_q  <= SDRAM_DQ;
		dq_out_q <= active_din_q;
		dq_oe_q  <= (state_q == ST_RCD) && wait_zero_q && active_we_q;
		SDRAM_CKE <= (state_q != ST_POWER_WAIT) || (init_wait_q == 16'd0);
		SDRAM_BA <= (state_q == ST_IDLE) ? take_addr[25:24] : active_ba_q;
		SDRAM_A <= 13'd0;
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_NOP;

		case (state_q)
			ST_NOP_WAIT: begin
				{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_PRECHARGE;
				SDRAM_A <= 13'b0_0100_0000_0000;
			end
			ST_INIT_TRP:
				if (wait_zero_q) {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AUTO_REFRESH;
			ST_INIT_RFC:
				if (wait_zero_q) begin
					{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= (init_ref_q != 3'd0) ? CMD_AUTO_REFRESH : CMD_LOAD_MODE;
					SDRAM_A <= (init_ref_q != 3'd0) ? 13'd0 : MODE_REG;
				end
			ST_IDLE: begin
				SDRAM_A <= take_addr[23:11];
				if (any_take) {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_ACTIVE;
				else if (refresh_take) {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AUTO_REFRESH;
			end
			ST_RCD: begin
				SDRAM_A <= {active_we_q ? ~active_be_q : 2'b00, 1'b1, active_col_q};
				if (wait_zero_q) {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= active_we_q ? CMD_WRITE : CMD_READ;
			end
			default: ;
		endcase
	end

	always_ff @(posedge clk) begin
		if (reset) begin
			state_q <= ST_POWER_WAIT;
			init_done_q <= 1'b0;
			init_wait_q <= T_POWER_WAIT - 16'd1;
			init_ref_q <= 3'd7;
			wait_q <= 5'd0;
			wait_zero_q <= 1'b1;
			gap_q <= 5'd0;
			gap_zero_q <= 1'b1;
			active_port_q <= 2'd0;
			active_we_q <= 1'b0;
			active_col_q <= 10'd0;
			active_ba_q <= 2'd0;
			active_din_q <= 16'd0;
			active_be_q <= 2'b00;
			p0_busy_q <= 1'b1;
			p1_busy_q <= 1'b1;
			p2_busy_q <= 1'b1;
			p0_ready <= 1'b1;
			p1_ready <= 1'b1;
			p2_ready <= 1'b1;
			p0_dout <= 16'd0;
			p1_dout <= 16'd0;
			p2_dout <= 16'd0;
			refresh_debt_q <= 3'd0;
			refresh_old_q <= 1'b0;
		end else begin
			refresh_old_q <= refresh;

			if (!wait_zero_q) begin
				wait_q <= wait_q - 1'd1;
				wait_zero_q <= (wait_q == 5'd1);
			end
			if (!gap_zero_q) begin
				gap_q <= gap_q - 1'd1;
				gap_zero_q <= (gap_q == 5'd1);
			end

			// Refresh debt saturates; one is paid per REFRESH.
			if (refresh_edge && !refresh_take) begin
				if (refresh_debt_q != 3'd7) refresh_debt_q <= refresh_debt_q + 3'd1;
			end else if (!refresh_edge && refresh_take) begin
				refresh_debt_q <= refresh_debt_q - 3'd1;
			end

			case (state_q)
				// CKE low for 200 us, a NOP, PRECHARGE ALL, eight refreshes, LOAD MODE.
				ST_POWER_WAIT: begin
					if (init_wait_q != 16'd0) init_wait_q <= init_wait_q - 16'd1;
					else state_q <= ST_NOP_WAIT;
				end

				ST_NOP_WAIT: begin
					state_q <= ST_INIT_TRP;
					wait_q <= W_RP;
					wait_zero_q <= 1'b0;
				end

				ST_INIT_TRP: begin
					if (wait_zero_q) begin
						state_q <= ST_INIT_RFC;
						wait_q <= W_RFC_INIT;
						wait_zero_q <= 1'b0;
					end
				end

				ST_INIT_RFC: begin
					if (wait_zero_q) begin
						init_ref_q <= init_ref_q - 3'd1;
						wait_q <= W_RFC_INIT;
						wait_zero_q <= 1'b0;
						if (init_ref_q == 3'd0) begin
							state_q <= ST_INIT_MRD;
							wait_q <= W_MRD;
						end
					end
				end

				ST_INIT_MRD: begin
					if (wait_zero_q) begin
						init_done_q <= 1'b1;
						p0_busy_q <= 1'b0;
						p1_busy_q <= 1'b0;
						p2_busy_q <= 1'b0;
						state_q <= ST_IDLE;
					end
				end

				ST_IDLE: begin
					if (any_take) begin
						active_col_q <= take_addr[10:1];
						active_ba_q <= take_addr[25:24];
						if (p0_take) begin
							active_port_q <= 2'd0;
							active_we_q <= p0_we;
							active_din_q <= p0_din;
							active_be_q <= p0_be;
							p0_busy_q <= 1'b1;
							p0_ready <= 1'b0;
						end else if (p1_take) begin
							active_port_q <= 2'd1;
							active_we_q <= p1_we;
							active_din_q <= p1_din;
							active_be_q <= p1_be;
							p1_busy_q <= 1'b1;
							p1_ready <= 1'b0;
						end else begin
							active_port_q <= 2'd2;
							active_we_q <= p2_we;
							active_din_q <= p2_din;
							active_be_q <= p2_be;
							p2_busy_q <= 1'b1;
							p2_ready <= 1'b0;
						end
						state_q <= ST_RCD;
						wait_q <= W_RCD;
						wait_zero_q <= 1'b0;
						gap_q <= W_GAP;
						gap_zero_q <= 1'b0;
					end else if (refresh_take) begin
						state_q <= ST_REFRESH_WAIT;
						wait_q <= W_RFC;
						wait_zero_q <= 1'b0;
					end
				end

				// READ or WRITE with A10 set, so the bank closes by itself.
				ST_RCD: begin
					if (wait_zero_q) begin
						if (active_we_q) begin
							case (active_port_q)
								2'd0: begin p0_busy_q <= 1'b0; p0_ready <= 1'b1; end
								2'd1: begin p1_busy_q <= 1'b0; p1_ready <= 1'b1; end
								default: begin p2_busy_q <= 1'b0; p2_ready <= 1'b1; end
							endcase
							state_q <= ST_IDLE;
						end else begin
							state_q <= ST_READ_WAIT;
							wait_q <= W_CAS;
							wait_zero_q <= 1'b0;
						end
					end
				end

				// dq_in_q holds the word sampled three clocks after READ was registered, taken on the fourth.
				ST_READ_WAIT: begin
					if (wait_zero_q) begin
						case (active_port_q)
							2'd0: begin p0_dout <= dq_in_q; p0_busy_q <= 1'b0; p0_ready <= 1'b1; end
							2'd1: begin p1_dout <= dq_in_q; p1_busy_q <= 1'b0; p1_ready <= 1'b1; end
							default: begin p2_dout <= dq_in_q; p2_busy_q <= 1'b0; p2_ready <= 1'b1; end
						endcase
						state_q <= ST_IDLE;
					end
				end

				ST_REFRESH_WAIT: begin
					if (wait_zero_q) state_q <= ST_IDLE;
				end

				default: begin
					state_q <= ST_POWER_WAIT;
					init_done_q <= 1'b0;
					init_wait_q <= T_POWER_WAIT - 16'd1;
					init_ref_q <= 3'd7;
					p0_busy_q <= 1'b1;
					p1_busy_q <= 1'b1;
					p2_busy_q <= 1'b1;
				end
			endcase
		end
	end

endmodule

`default_nettype wire
