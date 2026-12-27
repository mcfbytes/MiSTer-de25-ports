//============================================================================
//
//  SDRAM controller, the DE25-Nano's text
//  Copyright (C) 2021 Alexey Melnikov
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//
//============================================================================

// rtl/mister/sdram.sv for the DE25-Nano's 1.8 V chip at 112 MHz: CAS latency 3, tRCD 3 clocks, refresh 9 clocks, and the
// core still gets WAIT and its data in the DE10's clocks. The schedule and its proof: de25/NOTES.md, "SDRAM".
module sdram
(
	input             clk,
	input             clk_ph,      // clk at SDRAM_CLK's phase (the core's pll, de25/core_mhz)
	input             clk_56,      // half of clk: every request comes from it or from a slower clock on its edges
	input             init,        // ~locked: asynchronous
	output            ready,       // the chip is started

	output reg [12:0] SDRAM_A,
	inout      [15:0] SDRAM_DQ,
	output      [1:0] SDRAM_BA,
	output            SDRAM_DQML,
	output            SDRAM_DQMH,
	output reg        SDRAM_nWE,
	output reg        SDRAM_nCAS,
	output reg        SDRAM_nRAS,
	output            SDRAM_nCS,
	output            SDRAM_CKE,
	output            SDRAM_CLK,

	input      [20:0] RAM_A_ADDR,
	input             RAM_A_REQ,
	input             RAM_A_RD_n,
	input       [7:0] RAM_A_DI,
	output      [7:0] RAM_A_DO,
	output reg        RAM_A_WAIT,

	input      [20:0] RAM_B_ADDR,
	input             RAM_B_REQ,
	output      [7:0] RAM_B_DO
);

assign SDRAM_nCS = 0;
assign SDRAM_CKE = 1;
assign SDRAM_BA  = 0;              // the core's 2 MB are in bank 0
assign {SDRAM_DQMH,SDRAM_DQML} = SDRAM_A[12:11];

localparam [12:0] MODE = {3'b000, 1'b1, 2'b00, 3'd3, 1'b0, 3'd1}; // single writes, CAS latency 3, sequential, burst of 2

// `state` counts the clocks since the edge that took the request, which also loads ACTIVE or REFRESH into the pins
localparam [3:0] S_IDLE  = 4'd0;
localparam [3:0] S_CAS   = 4'd3;   // READ or WRITE, with auto precharge
localparam [3:0] S_READY = 4'd7;   // the first word goes into data_reg, WAIT falls
localparam [3:0] S_RFSH  = 4'd8;   // a refresh, and each step of the start-up, takes a clock more: 80.4 ns

localparam [2:0] CMD_NOP          = 3'b111;
localparam [2:0] CMD_ACTIVE       = 3'b011;
localparam [2:0] CMD_READ         = 3'b101;
localparam [2:0] CMD_WRITE        = 3'b100;
localparam [2:0] CMD_PRECHARGE    = 3'b010;
localparam [2:0] CMD_AUTO_REFRESH = 3'b001;
localparam [2:0] CMD_LOAD_MODE    = 3'b000;

localparam [1:0] MODE_NORMAL = 2'b00;
localparam [1:0] MODE_RESET  = 2'b01;
localparam [1:0] MODE_LDM    = 2'b10;
localparam [1:0] MODE_PRE    = 2'b11;

reg  [3:0] state = S_IDLE;

// Start-up, in steps of 9 clocks: 208 us of NOP, PRECHARGE ALL, 8 AUTO REFRESH, LOAD MODE. `mode` is set one step ahead.
reg [11:0] reset  = 12'd2600;
reg  [1:0] init_s = 2'b11;
reg  [1:0] mode   = MODE_RESET;
reg        run    = 0;
assign ready = run;
always @(posedge clk) begin
	init_s <= {init_s[0], init};

	if(init_s[1]) begin
		reset <= 12'd2600;
		mode  <= MODE_RESET;
		run   <= 0;
	end
	else if(!run && state == S_RFSH) begin
		if(reset != 0) begin
			reset <= reset - 1'd1;
			if(reset == 11)     mode <= MODE_PRE;
			else if(reset == 2) mode <= MODE_LDM;
			else                mode <= MODE_RESET;
		end
		else begin
			mode <= MODE_NORMAL;
			run  <= 1;
		end
	end
end

// requests: A, the CPU and DMA, by the rising edge of REQ and WAIT; B, Layer 2, by a toggle, with a deadline and no wait
reg  [20:2] last_a, last_b;        // the line of 4 bytes each port holds
reg         val_a = 0, val_b = 0;
reg  [31:0] data_a, data_b;
reg         old_a_req = 0, old_b_req = 0;
reg   [8:0] rfsh_cnt = 0;

wire        idle     = run && state == S_IDLE;
wire        a_edge   = ~old_a_req & RAM_A_REQ;
wire        a_fetch  = RAM_A_RD_n || !val_a || last_a != RAM_A_ADDR[20:2];
wire        a_go     = (a_edge && (a_fetch || rfsh_cnt[8])) || RAM_A_WAIT;
wire        b_new    = old_b_req ^ RAM_B_REQ;
wire        b_same   = val_b && last_b == RAM_B_ADDR[20:2];
wire        b_miss   = b_new && !b_same;

// A refresh is a clock longer than the DE10's. It hides that by starting on odd clocks only, those between two edges of
// clk_56: where the DE10 would start on the even clock that follows, it starts one clock early (de25/NOTES.md, "SDRAM")
reg         t56 = 0, t56_s = 0;
always @(posedge clk_56) t56 <= ~t56;
always @(posedge clk)  t56_s <= t56;
wire        odd      = t56 ^ t56_s;

wire        a_take   = idle && !b_miss && a_go && (a_fetch || odd);
wire        r_take   = idle && !b_miss && !a_go && &rfsh_cnt[8:1] && odd;
wire        b_take   = idle && b_miss;
reg         early = 0;

reg  [20:0] a;
reg   [7:0] data;
reg         we = 0, ram_req = 0, ch0_busy = 0, ch1_busy = 0;

// after S_READY the first word is taken from data_reg itself, and it goes into the line one clock later; so does the second
reg  [15:0] data_reg;
reg   [7:0] a_do, b_do;
reg         a_dir = 0, b_dir = 0, a_fill = 0, b_fill = 0, f_byte, f_half;
wire  [7:0] data_byte = f_byte ? data_reg[15:8] : data_reg[7:0];
assign RAM_A_DO = a_dir ? data_byte : a_do;
assign RAM_B_DO = b_dir ? data_byte : b_do;

initial RAM_A_WAIT = 0;

always @(posedge clk) begin
	data_reg <= SDRAM_DQ;

	if(~&rfsh_cnt) rfsh_cnt <= rfsh_cnt + 1'd1;

	if(b_new && b_same && !b_dir && !b_fill) begin
		old_b_req <= RAM_B_REQ;
		b_do <= data_b[(RAM_B_ADDR[1:0]*8) +:8];
	end

	if(idle) begin
		a        <= b_miss ? RAM_B_ADDR : RAM_A_ADDR;
		data     <= RAM_A_DI;
		we       <= a_take && RAM_A_RD_n;
		ram_req  <= b_take || (a_take && a_fetch);
		ch0_busy <= a_take;
		ch1_busy <= b_take;
		if(b_take) begin
			old_b_req <= RAM_B_REQ;
			last_b    <= RAM_B_ADDR[20:2];
			val_b     <= 1;
		end
		if(a_take) begin
			last_a    <= RAM_A_ADDR[20:2];
			val_a     <= ~RAM_A_RD_n;
		end
		if(r_take) rfsh_cnt <= 0;
		early    <= r_take && !rfsh_cnt[0];
	end

	a_dir  <= 0;
	b_dir  <= 0;
	a_fill <= a_dir;
	b_fill <= b_dir;
	if(a_dir) begin
		a_do <= data_byte;
		data_a[(f_half ? 16 : 0) +:16] <= data_reg;
	end
	if(b_dir) begin
		b_do <= data_byte;
		data_b[(f_half ? 16 : 0) +:16] <= data_reg;
	end
	if(a_fill) data_a[(f_half ? 0 : 16) +:16] <= data_reg;
	if(b_fill) data_b[(f_half ? 0 : 16) +:16] <= data_reg;

	if(state == (early ? S_RFSH : S_READY) && !ram_req) rfsh_cnt <= 0;   // the DE10's clock in both cases

	if(state == S_READY) begin
		if(ch0_busy) begin
			RAM_A_WAIT <= 0;
			if(!ram_req) a_do <= data_a[(a[1:0]*8) +:8];
			else if(we)  a_do <= data;
		end
		a_dir  <= ch0_busy && ram_req && !we;
		b_dir  <= ch1_busy;
		f_byte <= a[0];
		f_half <= a[1];
		ch0_busy <= 0;
		ch1_busy <= 0;
	end

	old_a_req <= RAM_A_REQ;
	if(a_edge) begin
		if(rfsh_cnt[8] || a_fetch) RAM_A_WAIT <= 1;
		else a_do <= data_a[(RAM_A_ADDR[1:0]*8) +:8];
	end

	if(!run || a_take || b_take || r_take || state != S_IDLE) begin
		state <= state + 1'd1;
		if(state == ((run && ram_req) ? S_READY : S_RFSH)) state <= S_IDLE;
	end
end

// The pins' registers load in every clock. The row is the address bits that come straight from the CPU; the bits behind the
// MMU are in the column, three clocks later. Nothing but this controller reads the SDRAM, so the order is free.
reg [15:0] dq_o;
reg        dq_oe = 0;
assign SDRAM_DQ = dq_oe ? dq_o : 16'hZZZZ;

initial {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} = CMD_NOP;   // at 000 the chip's first clock would be a LOAD MODE

always @(posedge clk) begin
	dq_o  <= {data,data};
	dq_oe <= run && state == S_CAS && ram_req && we;

	{SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_NOP;
	if(run) begin
		if(b_take || (a_take && a_fetch))        {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_ACTIVE;
		else if(a_take || r_take)                {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AUTO_REFRESH;
		if(state == S_CAS && ram_req)            {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= we ? CMD_WRITE : CMD_READ;
	end
	else if(state == S_IDLE) begin
		if(mode == MODE_PRE)                     {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_PRECHARGE;
		if(mode == MODE_LDM)                     {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_LOAD_MODE;
		if(mode == MODE_RESET && reset >= 2 && reset <= 9)
		                                         {SDRAM_nRAS, SDRAM_nCAS, SDRAM_nWE} <= CMD_AUTO_REFRESH;
	end

	if(!run)                 SDRAM_A <= (mode == MODE_LDM) ? MODE : (mode == MODE_PRE) ? 13'h0400 : 13'd0;
	else if(state == S_IDLE) SDRAM_A <= {2'b00, b_miss ? RAM_B_ADDR[12:2] : RAM_A_ADDR[12:2]};
	else if(state == S_CAS)  SDRAM_A <= {we & ~a[0], we & a[0], 2'b10, a[20:13], a[1]};
	else                     SDRAM_A <= 13'd0;
end

de25_sdram_clk sdramclk(.clk(clk_ph), .SDRAM_CLK(SDRAM_CLK));

endmodule
