// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  jag_sdram.sv -- the Jaguar core's SDRAM controller on the DE25-Nano
//
//  From rtl/mem/sdram_dual.sv, copyright (c) 2015-2019 Sorgelig, some parts from
//  http://hamsterworks.co.nz/mediawiki/index.php/Simple_SDRAM_Controller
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
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================

`default_nettype none

// CONTRACT (de25/NOTES.md, "SDRAM"). One IS42VM16320G gives the console the timing of the DE10 build's two modules:
// all 64 bits of a DRAM word lie in one row of bank 0 (this chip has 10 column bits), the last word of a read reaches
// ch1_dout from the pin register (dq_reg), and ch1_reqw is one clock earlier than the DE10's. No wait state, no FastRAM.
// ch1 is the console's DRAM, driven by its own RAS, CAS and refresh. ch2 is the cartridge and the BIOSes, banks 2 and 3.
// At 106.36 MHz, CL2, BL2, in clocks: tRCD 2, tRP 2, tRAS 5, tRC 7, tWR 2, tRFC 9 (tb/de25/jag_sdram.sh checks them in ns).
module sdram
(
	input  wire        init,         // restart the chip
	input  wire        clk,          // 106.36 MHz
	input  wire        clk_ph,       // clk at the phase SDRAM_CLK needs (de25/core_mhz)

	inout  wire [15:0] SDRAM_DQ,
	output reg  [12:0] SDRAM_A = 0,
	output wire        SDRAM_DQML,
	output wire        SDRAM_DQMH,
	output reg   [1:0] SDRAM_BA = 0,
	output wire        SDRAM_nCS,
	output wire        SDRAM_nWE,
	output wire        SDRAM_nRAS,
	output wire        SDRAM_nCAS,
	output wire        SDRAM_CKE,
	output wire        SDRAM_CLK,

	input  wire [10:3] ch1_addr,     // column of a read
	input  wire  [9:0] ch1_caddr,    // row of an activate, column of a write
	output wire [63:0] ch1_dout,
	input  wire [63:0] ch1_din,
	input  wire        ch1_reqr,     // read the open row
	input  wire        ch1_reqw,     // write the open row
	input  wire        ch1_ref,      // refresh
	input  wire        ch1_act,      // open a row
	input  wire        ch1_pch,      // close it
	input  wire  [7:0] ch1_be,

	input  wire [23:1] ch2_addr,
	input  wire        ch2_addr_ext, // 1: the BIOSes, above the cartridge
	output reg  [31:0] ch2_dout = 0,
	input  wire [15:0] ch2_din,
	input  wire        ch2_req,
	input  wire        ch2_rnw,
	input  wire  [1:0] ch2_be,
	output reg         ch2_ready = 0, // no request waits or runs
	output reg         ch2_busy = 0,  // a request is latched and not yet taken
	input  wire [23:0] ch2_page,      // GameDrive: the SDRAM page of each 1 MB cartridge page 0-5

	input  wire        self_refresh   // 1: refresh here, the console is stopped; 0: on ch1_ref
);

localparam [12:0] MODE       = 13'b000_1_00_010_0_001;   // single writes, CL2, sequential, burst of 2
localparam [13:0] PERIOD     = 14'd780;                  // 7.33 us; 8,192 rows in 64 ms need 7.81
localparam [13:0] START      = 14'd11000;                // to 16,383 and round once more: 203 us of NOP, then the list below
localparam [13:0] T_PRE      = 14'h3F80, T_REF1 = T_PRE + 14'd3, T_REF8 = T_PRE + 14'd73, T_MODE = T_PRE + 14'd83;

localparam [2:0] CMD_NOP = 3'b111, CMD_ACTIVE = 3'b011, CMD_READ = 3'b101, CMD_WRITE = 3'b100, CMD_PRECHARGE = 3'b010,
	CMD_REFRESH = 3'b001, CMD_MODE = 3'b000;

localparam [4:0] S_START = 0, S_IDLE = 1, S_ACT = 2, S_PRE = 3, S_RD1 = 4, S_RD2 = 5, S_RD3 = 6, S_RD4 = 7, S_WR1 = 8,
	S_WR2 = 9, S_WR3 = 10, S_C1 = 11, S_C2 = 12, S_C3 = 13, S_C4 = 14, S_C5 = 15, S_RF0 = 16, S_RF1 = 17, S_RF8 = 24;

reg  [4:0] state = S_START;
reg [13:0] count = START, ref_at = T_REF1;
reg        lap1 = 1;             // start-up: count has not wrapped yet
reg  [2:0] command = CMD_NOP;

assign SDRAM_nCS = 1'b0;
assign SDRAM_CKE = 1'b1;
assign {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = command;
assign {SDRAM_DQMH, SDRAM_DQML} = SDRAM_A[12:11];
de25_sdram_clk sdram_clk(.clk(clk_ph), .SDRAM_CLK(SDRAM_CLK));

// pin registers, loaded on every clock (no clock enable in an I/O cell)
reg [15:0] dq_out = 0, dq_reg = 0;
reg        dq_oe = 0;
assign SDRAM_DQ = dq_oe ? dq_out : 16'bZ;
always @(posedge clk) dq_reg <= SDRAM_DQ;

// a READ on edge e has its words in dq_reg after e+3 and e+4
reg  [6:0] rd1 = 0;
reg  [4:0] rd2 = 0;
reg [63:0] dout_r = 0;
assign ch1_dout = {dout_r[63:48], rd1[0] ? dq_reg : dout_r[47:32], dout_r[31:0]};

// ch1 requests not yet taken, each with its address and data
reg        q_rd = 0, q_wr = 0, q_ref = 0, q_act = 0, q_pch = 0;
reg        row_open = 0;
reg  [7:0] rd_col = 0, wr_col = 0;
reg  [9:0] act_row = 0;
reg [63:0] wr_din = 0;
reg  [7:0] wr_be = 0;
wire        do_rd  = q_rd  | ch1_reqr;
wire        do_wr  = q_wr  | ch1_reqw;
wire        do_ref = q_ref | ch1_ref;
wire        do_act = q_act | ch1_act;
wire        do_pch = (q_pch | ch1_pch) & row_open;
wire  [7:0] rd_col_n = ch1_reqr ? ch1_addr : rd_col;
wire  [7:0] wr_col_n = ch1_reqw ? ch1_caddr[7:0] : wr_col;
wire [63:0] wr_din_n = ch1_reqw ? ch1_din : wr_din;
wire  [7:0] wr_be_n  = ch1_reqw ? ch1_be : wr_be;

// limits the console's own timing keeps; they hold a command back only if it ever would not
reg  [2:0] n_act = 0, n_rd = 0;  // clocks still to wait: ACTIVE to PRECHARGE, READ to WRITE
reg        n_wr = 0;             // the clock after the last WRITE
reg        n_c2 = 0;             // the clock after ch2's PRECHARGE

reg        c2_q = 0, c2_wr = 0, c2_ext = 0, r_wr = 0;
reg [23:1] c2_a = 0;
reg [15:0] c2_d = 0, r_d = 0;
reg  [1:0] c2_be = 0, r_be = 0, r_ba = 0;
reg  [3:0] c2_pg = 0;
reg  [9:0] r_col = 0;
wire       refresh_due = self_refresh && count > PERIOD;

always @(posedge clk) begin
	count <= count + 1'd1;

	rd1 <= rd1 >> 1;
	rd2 <= rd2 >> 1;
	if (rd1[3]) dout_r[31:16] <= dq_reg;
	if (rd1[2]) dout_r[15:0]  <= dq_reg;
	if (rd1[1]) dout_r[63:48] <= dq_reg;
	if (rd1[0]) dout_r[47:32] <= dq_reg;
	if (rd2[1]) ch2_dout[31:16] <= dq_reg;
	if (rd2[0]) ch2_dout[15:0]  <= dq_reg;

	q_rd  <= do_rd;
	q_wr  <= do_wr;
	q_ref <= do_ref;
	q_act <= do_act;
	q_pch <= do_pch;
	if (ch1_reqr) rd_col <= ch1_addr;
	if (ch1_act)  act_row <= ch1_caddr;
	if (ch1_reqw) begin
		wr_col <= ch1_caddr[7:0];
		wr_din <= ch1_din;
		wr_be  <= ch1_be;
	end

	if (n_act != 0) n_act <= n_act - 1'd1;
	if (n_rd != 0)  n_rd  <= n_rd - 1'd1;
	n_wr <= 0;
	n_c2 <= 0;

	command  <= CMD_NOP;
	SDRAM_A  <= 0;     // DQM low outside a write: a mask reaches read data two clocks later
	SDRAM_BA <= 0;
	dq_out   <= wr_din[15:0];
	dq_oe    <= 0;

	if (ch2_req) ch2_ready <= 0;
	else if (state == S_IDLE && !c2_q) ch2_ready <= 1;

	case (state)
		S_START: begin
			row_open <= 0;
			q_rd <= 0; q_wr <= 0; q_ref <= 0; q_act <= 0; q_pch <= 0;
			ref_at <= T_REF1;
			if (count == 1) lap1 <= 0;
			if (!lap1 && count == T_PRE) begin
				command <= CMD_PRECHARGE;
				SDRAM_A[10] <= 1;
			end
			if (!lap1 && count >= T_REF1) begin
				ref_at <= ref_at;
				if (count == ref_at && count <= T_REF8) begin     // eight, 10 clocks (94 ns) apart
					command <= CMD_REFRESH;
					ref_at  <= ref_at + 14'd10;
				end
			end
			if (!lap1 && count == T_MODE) begin
				command <= CMD_MODE;
				SDRAM_A <= MODE;
			end
			if (!lap1 && count == 0) state <= S_IDLE;
		end

		S_IDLE:
			if ((refresh_due || do_ref) && !row_open) begin
				state <= S_RF0;
				q_ref <= 0;
			end
			else if (do_act && !row_open) begin
				command  <= CMD_ACTIVE;
				SDRAM_A  <= {3'b000, ch1_act ? ch1_caddr : act_row};
				state    <= S_ACT;
				q_act    <= 0;
				row_open <= 1;
				n_act    <= 3'd4;
			end
			else if (do_pch || ((refresh_due || do_ref || do_act) && row_open)) begin
				// a refresh or an activate over an open row closes it first (only after a reset)
				if (n_act == 0 && !n_wr) begin
					command     <= CMD_PRECHARGE;
					state       <= S_PRE;
					q_pch       <= 0;
					row_open    <= 0;
				end
			end
			else if (!row_open && (do_rd || do_wr)) begin
				// no row: the console addressed its second, absent DRAM bank; there is nothing to do
				q_rd <= 0;
				q_wr <= 0;
			end
			else if (do_rd) begin
				command <= CMD_READ;
				SDRAM_A <= {3'b000, rd_col_n, 2'b00};
				state   <= S_RD1;
				rd1[6]  <= 1;
				q_rd    <= 0;
				rd_col  <= rd_col_n;
			end
			else if (do_wr) begin
				if (n_rd == 0) begin
					command <= CMD_WRITE;
					SDRAM_A <= {~wr_be_n[3:2], 1'b0, wr_col_n, 2'b00};
					dq_out  <= wr_din_n[31:16];
					dq_oe   <= 1;
					state   <= S_WR1;
					q_wr    <= 0;
				end
			end
			else if (c2_q && !n_c2) begin
				command  <= CMD_ACTIVE;
				SDRAM_BA <= {1'b1, c2_pg[3]};
				SDRAM_A  <= {c2_pg[2:0], c2_a[19:10]};
				r_ba     <= {1'b1, c2_pg[3]};
				r_col    <= {c2_ext, c2_a[9:1]};
				r_wr     <= c2_wr;
				r_d      <= c2_d;
				r_be     <= c2_be;
				c2_q     <= 0;
				ch2_busy <= 0;
				state    <= S_C1;
			end

		S_ACT, S_PRE, S_RD4: state <= S_IDLE;

		S_RD1: state <= S_RD2;
		S_RD2: begin
			command <= CMD_READ;
			SDRAM_A <= {3'b000, rd_col, 2'b10};
			state   <= S_RD3;
			n_rd    <= 3'd4;
		end
		S_RD3: state <= S_RD4;

		S_WR1: begin
			command <= CMD_WRITE;
			SDRAM_A <= {~wr_be[1:0], 1'b0, wr_col, 2'b01};
			dq_out  <= wr_din[15:0];
			dq_oe   <= 1;
			state   <= S_WR2;
		end
		S_WR2: begin
			command <= CMD_WRITE;
			SDRAM_A <= {~wr_be[7:6], 1'b0, wr_col, 2'b10};
			dq_out  <= wr_din[63:48];
			dq_oe   <= 1;
			state   <= S_WR3;
		end
		S_WR3: begin
			command <= CMD_WRITE;
			SDRAM_A <= {~wr_be[5:4], 1'b0, wr_col, 2'b11};
			dq_out  <= wr_din[47:32];
			dq_oe   <= 1;
			state   <= S_IDLE;
			n_wr    <= 1;
		end

		// ch2: ACTIVE, one READ or WRITE two clocks later, PRECHARGE five after ACTIVE. No auto precharge: it would close
		// the row before tRAS, and the sheet does not say that the chip waits.
		S_C1: state <= S_C2;
		S_C2: begin
			command  <= r_wr ? CMD_WRITE : CMD_READ;
			SDRAM_BA <= r_ba;
			SDRAM_A  <= {r_wr ? ~r_be : 2'b00, 1'b0, r_col};
			dq_out   <= r_d;
			dq_oe    <= r_wr;
			rd2[4]   <= ~r_wr;
			if (!r_wr) n_rd <= 3'd4;
			state    <= S_C3;
		end
		S_C3: state <= S_C4;
		S_C4: state <= S_C5;
		S_C5: begin
			command  <= CMD_PRECHARGE;
			SDRAM_BA <= r_ba;
			state    <= S_IDLE;
			n_c2     <= 1;
		end

		S_RF0: begin
			command <= CMD_REFRESH;
			count   <= count - PERIOD + 1'd1;
			state   <= S_RF1;
		end
		S_RF8: state <= S_IDLE;
		default: state <= state + 1'd1;   // S_RF1 to S_RF7
	endcase

	if (ch2_req) begin
		c2_q     <= 1;
		ch2_busy <= 1;
		c2_a     <= ch2_addr;
		c2_ext   <= ch2_addr_ext;
		c2_wr    <= ~ch2_rnw;
		c2_d     <= ch2_din;
		c2_be    <= ch2_be;
		c2_pg    <= (ch2_addr[23:20] < 4'd6) ? ch2_page[{ch2_addr[22:20], 2'b00} +: 4] : ch2_addr[23:20];
	end

	if (init) begin
		state     <= S_START;
		count     <= START;
		lap1      <= 1;
		command   <= CMD_NOP;
		dq_oe     <= 0;
		ch2_ready <= 0;
	end
end

endmodule

`default_nettype wire
