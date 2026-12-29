//
// sdram.v
// This version refreshes when the channel reads the same 16bit word 2 times, and also whenever a refresh is due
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

// rtl/sdram.sv for the DE25-Nano's 1.8 V chips, channel 0 only: ch0_dout changes on the same clock as upstream's.
// New: READ one clock later, start-up, guaranteed refresh, a write latch, pin registers (de25/NOTES.md, "SDRAM").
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
	input             clk_ph,     // clk at the phase the chip needs (de25/core_up)

	input      [24:0] ch0_addr,
	input             ch0_rd,     // a level: a rise starts a read, at least 14 clocks after the last one
	input             ch0_wr,     // a rise starts a write
	input       [7:0] ch0_din,
	output reg  [7:0] ch0_dout,
	output reg        ch0_busy    // starting up, or a write is waiting or running
);

parameter [12:0] INIT_WAIT = 13'd7100;   // 200 us at 35.464 MHz
parameter  [7:0] REF_EVERY = 8'd248;     // 7 us: 8192 refreshes in 64 ms are one in 7.8 us (277 clocks)

assign SDRAM_nCS = 1'b0;
assign SDRAM_CKE = 1'b1;
assign {SDRAM_DQMH,SDRAM_DQML} = SDRAM_A[12:11];

localparam [12:0] MODE = {3'b000, 1'b1, 2'b00, 3'd2, 1'b0, 3'd0};   // single writes, CL2, sequential, burst 1

localparam [2:0] STATE_IDLE  = 3'd0;
localparam [2:0] STATE_START = 3'd1;   // ACTIVE, or a refresh
localparam [2:0] STATE_CONT  = 3'd3;   // READ or WRITE with auto precharge
localparam [2:0] STATE_LAST  = 3'd6;   // dq_in holds the word, taken 2 clocks after the READ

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
reg        rd = 1'b0;             // the slot answers a read (from the chip, or from last_data)
reg        ram_req = 1'b0;        // the slot goes to the chip; without it the slot is a refresh
reg        old_rd = 1'b0, old_wr = 1'b0;
reg [24:1] last_a = '1;
reg [15:0] last_data = 16'd0;
reg [15:0] dq_in = 16'd0;

reg        wr_pend = 1'b0;
reg [24:0] wr_addr = 25'd0;
reg  [7:0] wr_data = 8'd0;

reg  [7:0] ref_age = 8'd0;
wire       ref_due = ref_age == REF_EVERY;
reg  [2:0] rd_low = 3'd0;         // clocks ch0_rd has been low: 2 while the console runs, 7 and more in a download

wire       normal = mode == MODE_NORMAL;

initial begin
	ch0_busy = 1'b1;
	ch0_dout = 8'd0;
end

// access manager
always @(posedge clk) begin
	old_rd <= old_rd & ch0_rd;
	old_wr <= ch0_wr;
	rd_low <= ch0_rd ? 3'd0 : rd_low + {2'd0, ~&rd_low};

	if(state == STATE_START && !ram_req) ref_age <= 8'd0;
	else if(!ref_due) ref_age <= ref_age + 8'd1;

	if(!normal || state != STATE_IDLE) state <= (state == STATE_LAST) ? STATE_IDLE : state + 3'd1;

	if(normal && state == STATE_IDLE) begin
		ram_req  <= 1'b0;
		we       <= 1'b0;
		rd       <= 1'b0;
		ch0_busy <= wr_pend;
		if(wr_pend) begin
			wr_pend   <= 1'b0;
			we        <= 1'b1;
			ram_req   <= 1'b1;
			{bank,a}  <= wr_addr;
			data      <= {wr_data,wr_data};
			last_a    <= '1;
			state     <= STATE_START;
		end
		else if(~old_rd & ch0_rd) begin
			old_rd    <= 1'b1;
			rd        <= 1'b1;
			ram_req   <= (last_a != ch0_addr[24:1]);
			{bank,a}  <= ch0_addr;
			last_a    <= ch0_addr[24:1];
			state     <= STATE_START;
		end
		// nothing reads: a write that comes now waits in wr_pend, so a refresh may start at any time
		else if(ref_due && &rd_low) state <= STATE_START;
	end

	if(normal && state == STATE_LAST) begin
		// a refresh that is due follows the access: it ends 3 clocks before the console's next read
		if(ref_due) begin
			ram_req <= 1'b0;
			we      <= 1'b0;
			rd      <= 1'b0;
			state   <= STATE_START;
		end
		else ch0_busy <= wr_pend;

		if(rd) begin
			ch0_dout <= ram_req ? (a[0] ? dq_in[15:8] : dq_in[7:0]) : (a[0] ? last_data[15:8] : last_data[7:0]);
			if(ram_req) last_data <= dq_in;
		end
		else if(we) ch0_dout <= data[7:0];
	end

	if(ch0_wr & ~old_wr) begin
		wr_pend  <= 1'b1;
		wr_addr  <= ch0_addr;
		wr_data  <= ch0_din;
		ch0_busy <= 1'b1;
	end
end

// start-up: wait, PRECHARGE ALL, 8 refreshes, the mode register
reg  [1:0] init_s = 2'b11;
reg [12:0] wait_cnt = 13'd0;
reg  [3:0] step = 4'd12;

always @(posedge clk) begin
	init_s <= {init_s[0], init};
	if(init_s[1]) begin
		wait_cnt <= 13'd0;
		step     <= 4'd12;
		mode     <= MODE_RESET;
	end
	else if(wait_cnt != INIT_WAIT) wait_cnt <= wait_cnt + 13'd1;
	else if(state == STATE_LAST && !normal) begin
		if(step != 4'd0) step <= step - 4'd1;
		case(step)
			4'd12:   mode <= MODE_PRE;
			4'd11, 4'd10, 4'd9, 4'd8, 4'd7, 4'd6, 4'd5, 4'd4: mode <= MODE_REF;
			4'd3:    mode <= MODE_RESET;
			4'd2:    mode <= MODE_LDM;
			4'd1:    mode <= MODE_RESET;
			default: mode <= MODE_NORMAL;
		endcase
	end
end

// the pins' registers; they have no enable, so the data loads every clock
reg [15:0] dq_out = 16'd0;
reg        dq_oe = 1'b0;
assign SDRAM_DQ = dq_oe ? dq_out : 16'bZ;

wire [1:0] dqm = {we & ~a[0], we & a[0]};
wire       cont = normal && ram_req && state == STATE_CONT;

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
end

de25_sdram_clk sdramclk(.clk(clk_ph), .SDRAM_CLK(SDRAM_CLK));

endmodule
