//
// sdram.v
//
// Static RAM controller implementation using SDRAM MT48LC16M16A2
//
// Copyright (c) 2015-2019 Sorgelig
//
// Some parts of SDRAM code used from project:
// http://hamsterworks.co.nz/mediawiki/index.php/Simple_SDRAM_Controller
//
// This source file is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published
// by the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version. 
//
// This source file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of 
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the 
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License 
// along with this program.  If not, see <http://www.gnu.org/licenses/>.
//
// ------------------------------------------
//
// rtl/sdram.sv (v2.1) for the DE25-Nano's 1.8 V chips. An access keeps that file's clocks. New: the start-up, the refresh rate, the gap
// from a write to a refresh, registers at the data pins, and a queue in which each write keeps its own address (de25/NOTES.md, "SDRAM").

module sdram
(
	input             init,        // high until the PLL has locked, any domain
	input             clk,         // 64 MHz; SDRAM_CLK is made outside (de25/core_mhz)

	inout      [15:0] SDRAM_DQ,    // 16 bit bidirectional data bus
	output reg [12:0] SDRAM_A,     // 13 bit multiplexed address bus
	output            SDRAM_DQML,  // two byte masks
	output            SDRAM_DQMH,  //
	output reg  [1:0] SDRAM_BA,    // two banks
	output            SDRAM_nCS,   // a single chip select
	output            SDRAM_nWE,   // write enable
	output            SDRAM_nRAS,  // row address select
	output            SDRAM_nCAS,  // columns address select
	output            SDRAM_CKE,   // clock enable

	input      [24:0] addr,        // byte address
	output      [7:0] dout,        // data output to cpu
	input       [7:0] din,         // data input from cpu
	input             we,          // cpu requests write: taken on the rising edge, with addr and din
	input             rd,          // cpu requests read: addr must hold until ready
	output reg        ready = 1'b0 // dout is valid and every write is done
);

// no burst configured
localparam BURST_LENGTH        = 3'b000;   // 000=1, 001=2, 010=4, 011=8
localparam ACCESS_TYPE         = 1'b0;     // 0=sequential, 1=interleaved
localparam CAS_LATENCY         = 3'd2;     // 2 for < 100MHz, 3 for >100MHz
localparam OP_MODE             = 2'b00;    // only 00 (standard operation) allowed
localparam NO_WRITE_BURST      = 1'b1;     // 0= write burst enabled, 1=only single access write
localparam [12:0] MODE         = {3'b000, NO_WRITE_BURST, OP_MODE, CAS_LATENCY, ACCESS_TYPE, BURST_LENGTH};

localparam [13:0] startup_refresh_max = 14'b11111111111111;
localparam [13:0] sdram_startup_cycles= 14'd13400;// PRECHARGE ALL comes 208us after `init`; the chip asks for 200us
// 8192 rows in 64ms are 500 clocks a row at 64MHz. The longest gap is a read taken at the second count: 489 clocks
localparam [13:0] refresh_after_access= 14'd400;  // straight after an access, where it delays the next one least
localparam [13:0] refresh_from_idle   = 14'd480;  // no access came

// SDRAM commands: nRAS, nCAS, nWE
localparam [2:0] CMD_NOP             = 3'b111;
localparam [2:0] CMD_ACTIVE          = 3'b011;
localparam [2:0] CMD_READ            = 3'b101;
localparam [2:0] CMD_WRITE           = 3'b100;
localparam [2:0] CMD_PRECHARGE       = 3'b010;
localparam [2:0] CMD_AUTO_REFRESH    = 3'b001;
localparam [2:0] CMD_LOAD_MODE       = 3'b000;

localparam [3:0] STATE_STARTUP = 4'd0;
localparam [3:0] STATE_OPEN_1  = 4'd1,  STATE_OPEN_2 = 4'd2;
localparam [3:0] STATE_IDLE    = 4'd3,  STATE_IDLE_1 = 4'd4,  STATE_IDLE_2 = 4'd5,  STATE_IDLE_3 = 4'd6;
localparam [3:0] STATE_IDLE_4  = 4'd7,  STATE_IDLE_5 = 4'd8,  STATE_IDLE_6 = 4'd9,  STATE_IDLE_7 = 4'd10;

reg  [3:0] state = STATE_STARTUP;
reg [13:0] refresh_count = startup_refresh_max - sdram_startup_cycles;
reg  [2:0] command = CMD_NOP;
reg [24:0] save_addr = 25'd0;
reg  [7:0] save_data = 8'd0;
reg        save_we = 1'b1;          // no word is held yet
reg  [1:0] init_s = 2'b11;
reg        old_we = 1'b0, old_rd = 1'b0;
reg        new_rd = 1'b0;
reg [CAS_LATENCY:0] data_ready_delay = '0;

assign SDRAM_nCS  = 1'b0;
assign SDRAM_nRAS = command[2];
assign SDRAM_nCAS = command[1];
assign SDRAM_nWE  = command[0];
assign SDRAM_CKE  = 1'b1;
assign {SDRAM_DQMH,SDRAM_DQML} = SDRAM_A[12:11];

// Writes wait here with their own address and byte. Two are enough: the third cannot start before `ready`
reg [24:0] wa0 = 25'd0, wa1 = 25'd0;
reg  [7:0] wd0 = 8'd0, wd1 = 8'd0;
reg  [1:0] wn = 2'd0;
wire       we_rise = we & ~old_we;
wire       take    = (state == STATE_IDLE) & (refresh_count <= refresh_from_idle);
wire       take_wr = take & (wn != 2'd0);
wire       take_rd = take & (wn == 2'd0) & new_rd;

always @(posedge clk) begin
	case({we_rise, take_wr})
		2'b10: begin
			if(wn == 2'd0) {wa0, wd0} <= {addr, din};
			else           {wa1, wd1} <= {addr, din};
			wn <= wn + 1'd1;
		end
		2'b01: begin
			{wa0, wd0} <= {wa1, wd1};
			wn <= wn - 1'd1;
		end
		2'b11: begin
			if(wn == 2'd1) {wa0, wd0} <= {addr, din};
			else begin
				{wa0, wd0} <= {wa1, wd1};
				{wa1, wd1} <= {addr, din};
			end
		end
		default: ;
	endcase
	if(init_s[1]) wn <= 2'd0;
end

// the data pins' registers have no enable, so that they fit the I/O cells: all three load on every clock
reg [15:0] dq_i = 16'd0, dq_o = 16'd0;
reg        dq_oe = 1'b0;
assign SDRAM_DQ = dq_oe ? dq_o : 16'bZZZZZZZZZZZZZZZZ;

always @(posedge clk) begin
	dq_i  <= SDRAM_DQ;
	dq_o  <= {save_data, save_data};
	dq_oe <= (state == STATE_OPEN_2) & save_we;
end

// for one clock the word comes straight from the pins' register, then from `data`
reg        fresh = 1'b0;
reg [15:0] data = 16'd0;
wire[15:0] word = fresh ? dq_i : data;
assign     dout = save_addr[0] ? word[15:8] : word[7:0];

always @(posedge clk) begin
	command <= CMD_NOP;
	SDRAM_A <= 13'd0;               // with the bank, loaded on every clock too
	SDRAM_BA<= save_addr[24:23];
	refresh_count  <= refresh_count+1'b1;

	data_ready_delay <= {1'b0, data_ready_delay[CAS_LATENCY:1]};

	fresh <= data_ready_delay[0];
	if(data_ready_delay[0]) ready <= (wn == 2'd0) & ~new_rd;
	if(fresh) data <= dq_i;

	case(state)
		// 208us of NOPs, PRECHARGE ALL, 8 refreshes and the mode register, 8 clocks (125ns) apart
		STATE_STARTUP: begin
			SDRAM_BA   <= 2'b00;

			case(refresh_count)
				startup_refresh_max-14'd79: begin
					command     <= CMD_PRECHARGE;
					SDRAM_A[10] <= 1'b1;  // all banks
				end
				startup_refresh_max-14'd71, startup_refresh_max-14'd63, startup_refresh_max-14'd55, startup_refresh_max-14'd47,
				startup_refresh_max-14'd39, startup_refresh_max-14'd31, startup_refresh_max-14'd23, startup_refresh_max-14'd15:
					command     <= CMD_AUTO_REFRESH;
				startup_refresh_max-14'd7: begin
					command     <= CMD_LOAD_MODE;
					SDRAM_A     <= MODE;
				end
				default: ;
			endcase

			if(!refresh_count) begin
				state   <= STATE_IDLE;
				ready   <= 1'b1;
			end
		end

		STATE_IDLE_7: state <= STATE_IDLE_6;
		STATE_IDLE_6: state <= STATE_IDLE_5;
		STATE_IDLE_5: state <= STATE_IDLE_4;
		STATE_IDLE_4: state <= STATE_IDLE_3;
		STATE_IDLE_3: state <= STATE_IDLE_2;
		STATE_IDLE_2: state <= STATE_IDLE_1;
		STATE_IDLE_1: begin
			state      <= STATE_IDLE;
			if(refresh_count > refresh_after_access) begin
				state    <= STATE_IDLE_7;
				command  <= CMD_AUTO_REFRESH;
				refresh_count <= 14'd0;
			end
		end

		STATE_IDLE: begin
			if(refresh_count > refresh_from_idle) state <= STATE_IDLE_1;
			else if(take_wr) begin
				save_addr<= wa0;
				save_data<= wd0;
				save_we  <= 1'b1;
				state    <= STATE_OPEN_1;
				command  <= CMD_ACTIVE;
				SDRAM_A  <= wa0[13:1];
				SDRAM_BA <= wa0[24:23];
			end
			else if(take_rd) begin
				new_rd   <= 1'b0;
				save_addr<= addr;
				save_we  <= 1'b0;
				state    <= STATE_OPEN_1;
				command  <= CMD_ACTIVE;
				SDRAM_A  <= addr[13:1];
				SDRAM_BA <= addr[24:23];
			end
		end

		// ACTIVE to READ or WRITE: 2 clocks, 31ns
		STATE_OPEN_1: state <= STATE_OPEN_2;

		STATE_OPEN_2: begin
			SDRAM_A     <= {save_we & ~save_addr[0], save_we & save_addr[0], 2'b10, save_addr[22:14]};
			if(save_we) begin
				command  <= CMD_WRITE;
				ready    <= (wn == 2'd0) & ~new_rd;
				state    <= STATE_IDLE_3; // WRITE to REFRESH: 3 clocks, 47ns
			end
			else begin
				command  <= CMD_READ;
				data_ready_delay[CAS_LATENCY] <= 1'b1;
				state    <= STATE_IDLE_5;
			end
		end

		default: state <= STATE_STARTUP;
	endcase

	old_we <= we;
	if(we_rise) ready <= 1'b0;

	old_rd <= rd;
	if(rd & ~old_rd) begin
		if(ready & ~save_we & (save_addr[24:1] == addr[24:1])) save_addr <= addr;
			else {ready, new_rd} <= {1'b0, 1'b1};
	end

	init_s <= {init_s[0], init};
	if(init_s[1]) begin
		state <= STATE_STARTUP;
		refresh_count <= startup_refresh_max - sdram_startup_cycles;
		ready <= 1'b0;
		new_rd <= 1'b0;
		save_we <= 1'b1;
	end
end

endmodule
