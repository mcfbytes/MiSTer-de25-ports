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

// rtl/sdram.sv for the DE25-Nano's 1.8 V chips. A command goes out in the same clock as there; what is new is the refresh
// rate, one refresh at a time, the start-up, and registers at the data pins (de25/NOTES.md, "SDRAM").
module sdram
(
   input             init,        // high until the PLL has locked, any domain
   input             clk,         // 42.95 MHz; SDRAM_CLK is made outside (de25/core_mhz)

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
                                  //
   input       [1:0] wtbt,        // 16bit mode:  bit1 - write high byte, bit0 - write low byte,
                                  // 8bit mode:  2'b00 - use addr[0] to decide which byte to write
                                  // Ignored while reading.
                                  //
   input      [24:0] addr,        // 25 bit address for 8bit mode. addr[0] = 0 for 16bit mode for correct operations.
   output     [15:0] dout,        // data output to cpu
   input      [15:0] din,         // data input from cpu
   input             we,          // cpu requests write
   input             rd,          // cpu requests read
   output reg        ready = 1'b0 // dout is valid. Ready to accept new read/write.
);

// no burst configured
localparam BURST_LENGTH        = 3'b000;   // 000=1, 001=2, 010=4, 011=8
localparam ACCESS_TYPE         = 1'b0;     // 0=sequential, 1=interleaved
localparam CAS_LATENCY         = 3'd2;     // 2 for < 100MHz, 3 for >100MHz
localparam OP_MODE             = 2'b00;    // only 00 (standard operation) allowed
localparam NO_WRITE_BURST      = 1'b1;     // 0= write burst enabled, 1=only single access write
localparam [12:0] MODE         = {3'b000, NO_WRITE_BURST, OP_MODE, CAS_LATENCY, ACCESS_TYPE, BURST_LENGTH};

localparam [13:0] sdram_startup_cycles= 14'd12100;// 282us at 42.95MHz; the chip asks for 200us
localparam [13:0] cycles_per_refresh  = 14'd328;  // clocks: 7.64us at 42.95MHz, 8192 rows in 63ms
localparam [13:0] refresh_from_idle   = cycles_per_refresh + 14'd16; // after an access it goes first; so one is always enough
localparam [13:0] startup_refresh_max = 14'b11111111111111;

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
localparam [3:0] STATE_WRITE   = 4'd3;
localparam [3:0] STATE_READ    = 4'd4;
localparam [3:0] STATE_IDLE    = 4'd5,  STATE_IDLE_1 = 4'd6,  STATE_IDLE_2 = 4'd7,  STATE_IDLE_3 = 4'd8;
localparam [3:0] STATE_IDLE_4  = 4'd9,  STATE_IDLE_5 = 4'd10, STATE_IDLE_6 = 4'd11, STATE_IDLE_7 = 4'd12;

reg  [3:0] state = STATE_STARTUP;
reg [13:0] refresh_count = startup_refresh_max - sdram_startup_cycles;
reg  [2:0] command = CMD_NOP;
reg [24:0] save_addr = 25'd0;
reg        save_we = 1'b1;          // no word is held yet
reg  [1:0] init_s = 2'b11;

reg        old_we = 1'b0, old_rd = 1'b0;
reg        new_we = 1'b0, new_rd = 1'b0;
reg [15:0] new_data = 16'd0;
reg  [1:0] new_wtbt = 2'd0;
reg [CAS_LATENCY:0] data_ready_delay = '0;

assign SDRAM_nCS  = 1'b0;
assign SDRAM_nRAS = command[2];
assign SDRAM_nCAS = command[1];
assign SDRAM_nWE  = command[0];
assign SDRAM_CKE  = 1'b1;
assign {SDRAM_DQMH,SDRAM_DQML} = SDRAM_A[12:11];

// the data pins' registers have no enable, so that they fit the I/O cells: all three load on every clock
reg [15:0] dq_i = 16'd0, dq_o = 16'd0;
reg        dq_oe = 1'b0;
assign SDRAM_DQ = dq_oe ? dq_o : 16'bZZZZZZZZZZZZZZZZ;

always @(posedge clk) begin
	dq_i  <= SDRAM_DQ;
	dq_o  <= new_wtbt ? new_data : {new_data[7:0], new_data[7:0]};
	dq_oe <= (state == STATE_WRITE);
end

// for one clock the word comes straight from the pins' register, then from `data`
reg        fresh = 1'b0;
reg [15:0] data = 16'd0;
wire[15:0] word = fresh ? dq_i : data;
assign     dout = save_addr[0] ? {word[7:0], word[15:8]} : word;

always @(posedge clk) begin
	command <= CMD_NOP;
	refresh_count  <= refresh_count+1'b1;

	data_ready_delay <= {1'b0, data_ready_delay[CAS_LATENCY:1]};

	fresh <= data_ready_delay[0];
	if(data_ready_delay[0]) ready <= 1;
	if(fresh) data <= dq_i;

	case(state)
		// 282us of NOPs, PRECHARGE ALL, 8 refreshes and the mode register, 8 clocks (186ns) apart
		STATE_STARTUP: begin
			SDRAM_A    <= 0;
			SDRAM_BA   <= 0;

			case(refresh_count)
				startup_refresh_max-14'd79: begin
					command     <= CMD_PRECHARGE;
					SDRAM_A[10] <= 1;  // all banks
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
				ready   <= 1;
				refresh_count <= 0;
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
			// a refresh that is due goes straight after an access, where it cannot delay the next one
			if(refresh_count > cycles_per_refresh) begin
				state    <= STATE_IDLE_7;
				command  <= CMD_AUTO_REFRESH;
				refresh_count <= refresh_count - cycles_per_refresh + 1'd1;
			end
		end

		STATE_IDLE: begin
			// no access came: refresh now, one only. A request meanwhile waits 9 clocks at most
			if(refresh_count > refresh_from_idle) state <= STATE_IDLE_1;
			else if(new_rd | new_we) begin
				new_we   <= 0;
				new_rd   <= 0;
				save_addr<= addr;
				save_we  <= new_we;
				state    <= STATE_OPEN_1;
				command  <= CMD_ACTIVE;
				SDRAM_A  <= addr[13:1];
				SDRAM_BA <= addr[24:23];
			end
		end

		// ACTIVE to READ or WRITE: 3 clocks, 70ns
		STATE_OPEN_1: begin
			SDRAM_A     <= '1;
			state       <= STATE_OPEN_2;
		end
		STATE_OPEN_2: begin
			SDRAM_A     <= {save_we & (new_wtbt ? ~new_wtbt[1] : ~save_addr[0]), save_we & (new_wtbt ? ~new_wtbt[0] :  save_addr[0]), 2'b10, save_addr[22:14]};
			state       <= save_we ? STATE_WRITE : STATE_READ;
		end

		STATE_READ: begin
			state       <= STATE_IDLE_5;
			command     <= CMD_READ;

			// Schedule reading the data values off the bus
			data_ready_delay[CAS_LATENCY] <= 1;
		end

		STATE_WRITE: begin
			state       <= STATE_IDLE_5;
			command     <= CMD_WRITE;
			ready       <= 1;
		end

		default: state <= STATE_STARTUP;
	endcase

	init_s <= {init_s[0], init};
	if(init_s[1]) begin
		state <= STATE_STARTUP;
		refresh_count <= startup_refresh_max - sdram_startup_cycles;
		ready <= 0;
	end

	old_we <= we;
	if(we & ~old_we) {ready, new_we, new_data, new_wtbt} <= {1'b0, 1'b1, din, wtbt};

	old_rd <= rd;
	if(rd & ~old_rd) begin
		if(ready & ~save_we & (save_addr[24:1] == addr[24:1])) save_addr <= addr;
			else {ready, new_rd} <= {1'b0, 1'b1};
	end
end

endmodule
