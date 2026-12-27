//
// sdram.v
// This version issues refresh when the channel reads the same 16bit word 2 times, and in the slots it is given
//
// sdram controller implementation
// Copyright (c) 2018 Sorgelig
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

// rtl/sdram.sv's channel 0 for the DE25-Nano's 1.8 V chips: tRCD is 2 clocks, and the data is out on the same clock as
// on the DE10. New: the 200 us start-up, the refresh slots, the pins' registers (de25/NOTES.md, "SDRAM").
module sdram
(
	inout      [15:0] SDRAM_DQ,
	output reg [12:0] SDRAM_A,
	output            SDRAM_DQML,
	output            SDRAM_DQMH,
	output reg  [1:0] SDRAM_BA,
	output            SDRAM_nCS,
	output reg        SDRAM_nWE,
	output reg        SDRAM_nRAS,
	output reg        SDRAM_nCAS,
	output            SDRAM_CLK,
	output            SDRAM_CKE,

	input             init,       // any domain: high until the PLL has locked
	input             clk,
	input             clk_ph,     // clk at the phase SDRAM_CLK needs (de25/core_mhz)
	input             ref_slot,   // rises where no request can come for the next 8 clocks

	input      [24:0] ch0_addr,
	input             ch0_rd,
	input             ch0_wr,
	input       [7:0] ch0_din,
	output      [7:0] ch0_dout,
	output reg        ch0_busy
);

parameter INIT_WAIT = 14'd12800;   // 200 us at 64 MHz
parameter REF_EVERY = 9'd448;      // 7 us: 8192 refreshes in 64 ms are one in 7.8 us

assign SDRAM_nCS = 0;
assign SDRAM_CKE = 1;
assign {SDRAM_DQMH,SDRAM_DQML} = SDRAM_A[12:11];

localparam [12:0] MODE = {3'b000, 1'b1, 2'b00, 3'd2, 1'b0, 3'd0};   // single writes, CL2, sequential, burst 1

localparam [2:0] STATE_IDLE  = 3'd0;
localparam [2:0] STATE_START = 3'd1;   // ACTIVE, or a refresh
localparam [2:0] STATE_CONT  = 3'd3;   // READ or WRITE with auto precharge, 2 clocks later (tRCD)
localparam [2:0] STATE_READY = 3'd6;   // read data
localparam [2:0] STATE_LAST  = STATE_READY;

localparam [2:0] MODE_NORMAL = 3'd0, MODE_RESET = 3'd1, MODE_LDM = 3'd2, MODE_PRE = 3'd3, MODE_REF = 3'd4;

localparam [2:0] CMD_NOP          = 3'b111;
localparam [2:0] CMD_ACTIVE       = 3'b011;
localparam [2:0] CMD_READ         = 3'b101;
localparam [2:0] CMD_WRITE        = 3'b100;
localparam [2:0] CMD_PRECHARGE    = 3'b010;
localparam [2:0] CMD_AUTO_REFRESH = 3'b001;
localparam [2:0] CMD_LOAD_MODE    = 3'b000;

reg  [2:0] state = STATE_IDLE;
reg  [2:0] mode = MODE_RESET;
reg [22:0] a = 23'd0;
reg  [1:0] bank = 2'd0;
reg [15:0] data = 16'd0;
reg        we = 1'b0;
reg        ram_req = 1'b0;
reg        old_rd = 1'b0, old_wr = 1'b0, old_slot = 1'b0, after_wr = 1'b0;
reg [24:1] last_a = '1;
reg  [8:0] ref_age = 9'd0;
wire       ref_due = ref_age >= REF_EVERY;

initial ch0_busy = 1'b0;

reg  [1:0] init_s = 2'b11;
reg [13:0] wait_cnt = 14'd0;
reg  [4:0] reset = 5'd15;

// access manager
always @(posedge clk) begin
	old_rd <= old_rd & ch0_rd;
	old_wr <= old_wr & ch0_wr;
	old_slot <= ref_slot;
	after_wr <= 1'b0;

	if(state == STATE_IDLE && mode == MODE_NORMAL) begin
		ram_req <= 0;
		we <= 0;
		ch0_busy <= 0;
		if((~old_rd & ch0_rd) | (~old_wr & ch0_wr)) begin
			old_rd <= ch0_rd;
			old_wr <= ch0_wr;
			we <= ch0_wr;
			{bank,a} <= ch0_addr;
			data <= {ch0_din,ch0_din};
			ram_req <= ch0_wr || (last_a != ch0_addr[24:1]);
			last_a <= ch0_wr ? '1 : ch0_addr[24:1];
			ch0_busy <= 1;
			state <= STATE_START;
		end
		// a refresh that is due goes where it cannot meet a request: in a slot, or straight after a download's write
		else if(ref_due && ((ref_slot & ~old_slot) | after_wr)) begin
			ch0_busy <= after_wr;
			state <= STATE_START;
		end
	end

	if(state == STATE_LAST) begin
		ch0_busy <= 0;
		after_wr <= we;
	end

	if(mode != MODE_NORMAL || state != STATE_IDLE || reset != 0) begin
		state <= state + 1'd1;
		if(state == STATE_LAST) state <= STATE_IDLE;
	end

	if(state == STATE_START && !ram_req) ref_age <= 9'd0;
	else if(!ref_due) ref_age <= ref_age + 1'd1;
end

// start-up: wait, PRECHARGE ALL, 8 refreshes, the mode register
always @(posedge clk) begin
	init_s <= {init_s[0], init};
	if(init_s[1]) begin
		wait_cnt <= 14'd0;
		reset <= 5'd15;
		mode <= MODE_RESET;
	end
	else if(wait_cnt < INIT_WAIT) wait_cnt <= wait_cnt + 1'd1;
	else if(state == STATE_LAST) begin
		if(reset != 0) begin
			reset <= reset - 5'd1;
			if(reset == 14)                    mode <= MODE_PRE;
			else if(reset <= 12 && reset >= 5) mode <= MODE_REF;
			else if(reset == 3)                mode <= MODE_LDM;
			else                               mode <= MODE_RESET;
		end
		else mode <= MODE_NORMAL;
	end
end

// the data pins' registers: they have no enable, so the data loads every clock
reg [15:0] dq_out = 16'd0, dq_in = 16'd0;
reg        dq_oe = 1'b0;
assign SDRAM_DQ = dq_oe ? dq_out : 16'bZ;

wire [1:0] dqm = {we & ~a[0], we & a[0]};
wire       normal = mode == MODE_NORMAL;
wire       cont = normal && ram_req && state == STATE_CONT;
reg [15:0] last_data = 16'd0;
reg        fresh = 1'b0;           // dq_in holds the word of the read that has just ended

always @(posedge clk) begin
	dq_in  <= SDRAM_DQ;
	dq_out <= data;
	dq_oe  <= cont && we;

	if(state == STATE_START) SDRAM_BA <= normal ? bank : 2'b00;

	{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_NOP;
	SDRAM_A <= 13'd0;
	if(state == STATE_START) case(mode)
		MODE_NORMAL: begin
			{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= ram_req ? CMD_ACTIVE : CMD_AUTO_REFRESH;
			if(ram_req) SDRAM_A <= a[13:1];
		end
		MODE_PRE: begin
			{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_PRECHARGE;
			SDRAM_A <= 13'b0010000000000;
		end
		MODE_REF: {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AUTO_REFRESH;
		MODE_LDM: begin
			{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_LOAD_MODE;
			SDRAM_A <= MODE;
		end
		default: ;
	endcase
	if(cont) begin
		{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= we ? CMD_WRITE : CMD_READ;
		SDRAM_A <= {dqm, 2'b10, a[22:14]};
	end

	fresh <= normal && state == STATE_READY && ch0_busy && ram_req && !we;
	if(fresh) last_data <= dq_in;
end

wire [15:0] word = fresh ? dq_in : last_data;
assign ch0_dout = we ? data[7:0] : a[0] ? word[15:8] : word[7:0];

de25_sdram_clk sdramclk(.clk(clk_ph), .SDRAM_CLK(SDRAM_CLK));

endmodule
