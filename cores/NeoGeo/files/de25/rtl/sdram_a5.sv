// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sdram_a5.sv -- rtl/mem/sdram.sv for the DE25-Nano's 1.8 V SDRAM (de25/NOTES.md, "SDRAM")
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

// The DE10 controller's cycle (ACTIVE, READ or WRITE two clocks later, CL2, seven clocks an access) with the chip's
// tRP, tRFC and tRAS kept. After Sorgelig's and furrtek's rtl/mem/sdram.sv (GPL-3.0-or-later), same ports and more.
module sdram
(
	input             init,        // reset to initialize RAM (any domain)
	input             clk,         // 96.0 or 96.67 MHz
	input             clk_ram,     // the same at the SDRAM clock's phase (de25/core_up, de25/vid_mhz)

	inout  wire [15:0] SDRAM_DQ,
	output reg  [12:0] SDRAM_A,
	output             SDRAM_DQML,
	output             SDRAM_DQMH,
	output reg   [1:0] SDRAM_BA,
	output             SDRAM_nCS,
	output             SDRAM_nWE,
	output             SDRAM_nRAS,
	output             SDRAM_nCAS,
	output             SDRAM_CKE,
	output             SDRAM_CLK,

	input      [26:1] addr,
	output reg [15:0] dout,
	input      [15:0] din,
	input             wr,
	input       [1:0] bs,          // bit1 - write high byte, bit0 - write low byte. Ignored while reading.
	input             rd,
	input             one,         // this read uses its first word only
	output reg        ready,
	input             refresh,

	input      [26:1] cpaddr,
	input      [15:0] cpdin,
	output reg        cprd,
	input             cpreq,
	output reg        cpbusy,

	input             quiesce,     // start nothing (any domain)
	output reg        parked       // quiesced, every bank closed and every wait over
);

localparam [2:0] CMD_NOP          = 3'b111;
localparam [2:0] CMD_ACTIVE       = 3'b011;
localparam [2:0] CMD_READ         = 3'b101;
localparam [2:0] CMD_WRITE        = 3'b100;
localparam [2:0] CMD_PRECHARGE    = 3'b010;
localparam [2:0] CMD_AUTO_REFRESH = 3'b001;
localparam [2:0] CMD_LOAD_MODE    = 3'b000;

localparam [12:0] MODE = 13'b000_1_00_010_0_010;   // single writes, CL2, sequential, burst of 4

localparam [14:0] CNT_START     = 15'h7FFF - 15'd20500;   // 212 us; no command in the first 209, the chip asks for 200

localparam [3:0]
	STATE_STARTUP =  0,
	STATE_WAIT    =  1,
	STATE_RW      =  2,
	STATE_WAITCP  =  3,
	STATE_CP      =  4,
	STATE_IDLE    =  5,
	STATE_IDLE_1  =  6,
	STATE_IDLE_2  =  7,
	STATE_IDLE_3  =  8,
	STATE_IDLE_4  =  9,
	STATE_IDLE_5  = 10,
	STATE_RFSH    = 11;

reg [14:0] start_cnt = CNT_START;
reg  [3:0] state     = STATE_STARTUP;
reg  [2:0] command   = CMD_NOP;
reg        chip      = 1'b0;
reg  [1:0] init_s    = 2'b11;
reg  [1:0] quiesce_s = 2'b00;

reg [15:0] dq_out;
reg        dq_oe = 1'b0;
assign SDRAM_DQ = dq_oe ? dq_out : 16'hZZZZ;

assign SDRAM_nCS  = chip;
assign SDRAM_nRAS = command[2];
assign SDRAM_nCAS = command[1];
assign SDRAM_nWE  = command[0];
assign SDRAM_CKE  = 1'b1;
assign {SDRAM_DQMH,SDRAM_DQML} = SDRAM_A[12:11];

de25_sdram_clk sdramclk(.clk(clk_ram), .SDRAM_CLK(SDRAM_CLK));

reg  [2:0] ready_dly = 3'd0;
reg        saved_wr, saved_one;
reg [12:0] cas_addr;
reg [15:0] saved_data;
reg  [8:0] cpcnt;
reg        old_cpreq   = 1'b0;
reg        refresh_old = 1'b0;
// the four-word read's auto precharge ends one clock after the next free slot: its bank waits that clock
reg        ap_v = 1'b0;
reg  [2:0] ap_bank;
reg        pre  = 1'b0;    // a one-word read or a write: PRECHARGE its bank three clocks after the command
reg  [1:0] rf   = 2'd0;    // the refresh's last clocks: chip 0 may start at 1, chip 1 at 0

wire       hold   = quiesce_s[1];
wire [2:0] a_bank = {addr[26], addr[24:23]};
wire       blk    = (ap_v & (a_bank == ap_bank)) | rf[1] | (rf[0] & addr[26]);

initial begin ready = 1'b0; cpbusy = 1'b0; cprd = 1'b0; parked = 1'b0; end

always @(posedge clk) begin
	init_s    <= {init_s[0], init};
	quiesce_s <= {quiesce_s[0], quiesce};
	start_cnt <= start_cnt + 1'b1;

	ready_dly <= {1'b0, ready_dly[2:1]};
	if(ready_dly[0]) ready <= 1;

	// both data registers run every clock, so they pack into the I/O cells
	dout   <= SDRAM_DQ;
	dq_out <= (state == STATE_CP) ? cpdin : saved_data;
	dq_oe  <= (state == STATE_CP) | (state == STATE_RW & saved_wr);

	parked  <= 0;
	command <= CMD_NOP;
	case (state)
		STATE_STARTUP: begin
			SDRAM_A  <= 0;
			SDRAM_BA <= 0;

			// the last 256 clocks: 128 for each chip, a command every 8 (tRFC): PRECHARGE all, 8 refreshes, the mode
			if (&start_cnt[14:8]) begin
				chip <= start_cnt[7];
				if (start_cnt[6:0] == 7'd8) begin
					command     <= CMD_PRECHARGE;
					SDRAM_A[10] <= 1;  // all banks
				end
				if (start_cnt[2:0] == 0 && start_cnt[6:3] >= 4'd2 && start_cnt[6:3] <= 4'd9) command <= CMD_AUTO_REFRESH;
				if (start_cnt[6:0] == 7'd88) begin
					command <= CMD_LOAD_MODE;
					SDRAM_A <= MODE;
				end
			end

			if (!start_cnt) begin
				state <= STATE_IDLE;
				ready <= 1;
			end
			cpbusy <= 0;
			cprd   <= 0;
			ap_v   <= 0;
			pre    <= 0;
			rf     <= 0;
		end

		STATE_RFSH: begin
			state   <= STATE_IDLE_5;
			command <= CMD_AUTO_REFRESH;
			chip    <= 1;
			rf      <= 2'd2;
		end

		STATE_IDLE_5: state <= STATE_IDLE_4;
		STATE_IDLE_4: state <= STATE_IDLE_3;
		STATE_IDLE_3: state <= STATE_IDLE_2;
		STATE_IDLE_2: begin
			state <= STATE_IDLE_1;
			if (pre) begin
				command     <= CMD_PRECHARGE;
				SDRAM_A[10] <= 0;
				pre         <= 0;
			end
		end
		STATE_IDLE_1: state <= STATE_IDLE;

		STATE_IDLE: begin
			ap_v <= 0;
			if (|rf) rf <= rf - 1'd1;
			if (hold) parked <= ~ap_v & ~|rf;
			else if ((refresh ^ refresh_old) & ~ap_v & ~|rf) begin
				state       <= STATE_RFSH;
				command     <= CMD_AUTO_REFRESH;
				chip        <= 0;
				refresh_old <= refresh;
			end
			else if (rd | wr) begin
				if (~blk) begin
					{cas_addr[12:9],SDRAM_BA,SDRAM_A,cas_addr[8:0]} <= {~wr ? 2'b00 : ~bs, 1'b1, addr[25:1]};
					chip       <= addr[26];
					saved_data <= din;
					saved_wr   <= wr;
					saved_one  <= one;
					command    <= CMD_ACTIVE;
					state      <= STATE_WAIT;
					ready      <= 0;
				end
			end
			else if (~ap_v & ~|rf) begin
				cpbusy    <= 0;
				cprd      <= 0;
				old_cpreq <= cpreq;
				if(~old_cpreq & cpreq) begin
					{cas_addr[12:9],SDRAM_BA,SDRAM_A,cas_addr[8:0]} <= {2'b00, 1'b0, cpaddr[25:1]};
					chip    <= cpaddr[26];
					cpbusy  <= 1;
					cpcnt   <= 511;
					command <= CMD_ACTIVE;
					state   <= STATE_WAITCP;
					cprd    <= 1;
				end
			end
		end

		STATE_WAIT: state <= STATE_RW;
		STATE_RW: begin
			state   <= STATE_IDLE_4;
			SDRAM_A <= cas_addr;
			if (saved_one | saved_wr) begin
				SDRAM_A[10] <= 0;
				pre         <= 1;
			end
			else begin
				ap_v    <= 1;
				ap_bank <= {chip, SDRAM_BA};
			end
			if (saved_wr) begin
				command <= CMD_WRITE;
				ready   <= 1;
			end
			else begin
				command      <= CMD_READ;
				ready_dly[2] <= 1;
			end
		end

		STATE_WAITCP: state <= STATE_CP;
		STATE_CP: begin
			SDRAM_A       <= {2'b00, !cpcnt, cas_addr[9:0]};
			cas_addr[8:0] <= cas_addr[8:0] + 1'd1;
			cpcnt         <= cpcnt - 1'd1;
			command       <= CMD_WRITE;
			if(!cpcnt) begin
				state <= STATE_IDLE_4;
				cprd  <= 0;
			end
		end

		default: state <= STATE_IDLE;
	endcase

	if (init_s[1]) begin
		state     <= STATE_STARTUP;
		start_cnt <= CNT_START;
	end
end

endmodule
