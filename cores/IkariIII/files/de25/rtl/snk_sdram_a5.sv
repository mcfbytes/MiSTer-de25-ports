// SPDX-License-Identifier: MIT
// The DE25-Nano's form of rtl/mem/sdram.vhd, Copyright (c) 2020 Josh Bassett (its MIT notice stands there and holds here).
// Same ports and, from the end of the start-up on, the same ack, valid and q on every clock (tb/de25/*_sdram.sh). What differs:
//   - REFRESH leaves one clock before the state machine enters its REFRESH state, so the chip gets 6 clocks (80 ns wanted), the core loses none
//   - 8 refreshes at the start, not 2; refresh_counter starts so that the first refresh after it comes when the DE10's does
//   - every pin has its own register without reset or enable; read data come in on cap_clk (de25/NOTES.md, "SDRAM")
`default_nettype none
module snk_sdram_a5 #(
	parameter integer READ_WAIT = 5        // length of a READ in clocks: rtl/mem/sdram.vhd's READ_WAIT
)
(
	input  wire        reset,              // released on clk
	input  wire        clk,                // 72 MHz
	input  wire        cap_clk,            // 72 MHz, later by the last phase of de25/core_mhz
	input  wire [22:0] addr,
	input  wire [31:0] data,
	input  wire        we,
	input  wire        req,
	output wire        ack,
	output reg         valid,
	output wire [31:0] q,
	output wire [12:0] sdram_a,
	output wire  [1:0] sdram_ba,
	inout  wire [15:0] sdram_dq,
	output wire        sdram_cke,
	output wire        sdram_cs_n,
	output wire        sdram_ras_n,
	output wire        sdram_cas_n,
	output wire        sdram_we_n,
	output wire        sdram_dqml,
	output wire        sdram_dqmh
);
// clocks of 13.889 ns; the names are rtl/mem/sdram.vhd's
localparam integer INIT_WAIT = 14401, PRECHARGE_WAIT = 2, INIT_REFRESH = 6, INIT_REFRESHES = 8;
localparam integer INIT_END = INIT_WAIT + PRECHARGE_WAIT + INIT_REFRESH * INIT_REFRESHES;
localparam integer INIT_DE10 = 14413;
localparam integer ACTIVE_WAIT = 2, REFRESH_WAIT = 5, WRITE_WAIT = 5, REFRESH_INTERVAL = 551;
localparam [12:0] MODE_REG = 13'h021;      // CL2, sequential burst of 2

localparam [2:0] INIT = 3'd0, MODE = 3'd1, IDLE = 3'd2, ACTIVE = 3'd3, READ = 3'd4, WRITE = 3'd5, REFRESH = 3'd6;
localparam [2:0] CMD_LOAD_MODE = 3'b000, CMD_REFRESH = 3'b001, CMD_PRECHARGE = 3'b010, CMD_ACTIVE = 3'b011,
                 CMD_WRITE = 3'b100, CMD_READ = 3'b101, CMD_NOP = 3'b111;

reg   [2:0] state = INIT, next_state;
reg  [13:0] wait_counter = 0;
reg   [9:0] refresh_counter = 0;
reg   [2:0] init_left = 0;                 // clocks to the next refresh of the start-up
reg         init_ref = 0;
reg  [23:0] addr_reg;
reg  [31:0] data_reg, q_reg;
reg         we_reg;
reg   [2:0] next_cmd;

wire active_done    = wait_counter == 14'(ACTIVE_WAIT - 1);
wire read_done      = wait_counter == 14'(READ_WAIT - 1);
wire write_done     = wait_counter == 14'(WRITE_WAIT - 1);
wire refresh_done   = wait_counter == 14'(REFRESH_WAIT - 1);
wire should_refresh = refresh_counter >= 10'(REFRESH_INTERVAL - 1);
wire start          = state == IDLE || (state == READ && read_done) || (state == WRITE && write_done) || (state == REFRESH && refresh_done);

// the state machine will enter REFRESH at the edge after the coming one
wire refresh_ahead  = refresh_counter >= 10'(REFRESH_INTERVAL - 2) &&
	(next_state == IDLE || (state == READ && wait_counter == 14'(READ_WAIT - 2)) || (state == WRITE && wait_counter == 14'(WRITE_WAIT - 2)));

always @* begin
	next_state = state;
	next_cmd   = CMD_NOP;
	case (state)
	INIT:
		if (wait_counter == 14'(INIT_WAIT - 1)) next_cmd = CMD_PRECHARGE;
		else if (init_ref) next_cmd = CMD_REFRESH;
		else if (wait_counter == 14'(INIT_END - 1)) begin next_state = MODE; next_cmd = CMD_LOAD_MODE; end
	MODE: next_state = IDLE;
	ACTIVE:
		if (active_done) begin next_state = we_reg ? WRITE : READ; next_cmd = we_reg ? CMD_WRITE : CMD_READ; end
	default:                               // IDLE, and the last clock of READ, WRITE and REFRESH
		if (start) begin
			if (state != REFRESH && should_refresh) next_state = REFRESH;
			else if (req) begin next_state = ACTIVE; next_cmd = CMD_ACTIVE; end
			else next_state = IDLE;
		end
	endcase
	if (refresh_ahead) next_cmd = CMD_REFRESH;
end

always @(posedge clk or posedge reset) begin
	if (reset) begin
		state <= INIT;
		wait_counter <= 0;
		refresh_counter <= 10'd1023 - 10'(INIT_END - INIT_DE10) + 10'd1;
		init_left <= 0;
		init_ref <= 0;
	end else begin
		state <= next_state;
		wait_counter <= (state != next_state) ? 14'd0 : wait_counter + 14'd1;
		refresh_counter <= (state == REFRESH && wait_counter == 0) ? 10'd0 : refresh_counter + 10'd1;
		// high in the clock before each REFRESH of the start-up
		init_ref <= state == INIT && wait_counter >= 14'(INIT_WAIT + PRECHARGE_WAIT - 2) && wait_counter < 14'(INIT_END - 3) && init_left == 0;
		if (state != INIT || wait_counter < 14'(INIT_WAIT + PRECHARGE_WAIT - 2)) init_left <= 0;
		else init_left <= (init_left == 0) ? 3'(INIT_REFRESH - 1) : init_left - 3'd1;
	end
end

always @(posedge clk) if (start) begin
	addr_reg <= {addr, 1'b0};
	data_reg <= data;
	we_reg   <= we;
end

// The pins' registers: none has a reset or an enable, and an I/O cell must not get one made up (Error 14996)
(* altera_attribute = "-name AUTO_CLOCK_ENABLE_RECOGNITION OFF", preserve *) reg  [2:0] cmd = CMD_NOP;
(* altera_attribute = "-name AUTO_CLOCK_ENABLE_RECOGNITION OFF", preserve *) reg [12:0] a_out = 13'h400;
(* altera_attribute = "-name AUTO_CLOCK_ENABLE_RECOGNITION OFF", preserve *) reg  [1:0] ba_out = 0;
(* altera_attribute = "-name AUTO_CLOCK_ENABLE_RECOGNITION OFF", preserve *) reg [15:0] dq_out = 0;
(* altera_attribute = "-name AUTO_CLOCK_ENABLE_RECOGNITION OFF", preserve, dont_merge *) reg [15:0] dq_oe = 0;
(* altera_attribute = "-name AUTO_CLOCK_ENABLE_RECOGNITION OFF", preserve *) reg [15:0] dq_in;
reg [15:0] sampled_data;                   // the DE10's register of this name, one value a clock
wire column = (state == ACTIVE && active_done) || (state == READ && !read_done) || (state == WRITE && !write_done);
always @(posedge clk) begin
	cmd <= next_cmd;
	// decoded from the state alone, never from req: a row goes out wherever an ACTIVE may, and cmd says whether it is one
	if (state == INIT)      begin a_out <= (wait_counter == 14'(INIT_END - 1)) ? MODE_REG : 13'h400; ba_out <= 2'd0; end
	else if (column)        begin a_out <= {4'b0010, addr_reg[8:0]}; ba_out <= addr_reg[23:22]; end      // A10: auto precharge
	else                    begin a_out <= addr[20:8]; ba_out <= addr[22:21]; end
	dq_out <= (state == WRITE && wait_counter == 0) ? data_reg[15:0] : data_reg[31:16];
	dq_oe  <= {16{(state == ACTIVE && active_done && we_reg) || (state == WRITE && wait_counter == 0)}};
end
genvar i;
generate for (i = 0; i < 16; i = i + 1) begin : g_dq
	assign sdram_dq[i] = dq_oe[i] ? dq_out[i] : 1'bz;
end endgenerate

always @(posedge cap_clk) dq_in <= sdram_dq;
always @(posedge clk) sampled_data <= dq_in;

// READ_WAIT 5 is IkariIII's and SearchAndRescue's; a longer READ takes the same word later, through late
reg [15:0] late;
always @(posedge clk) late <= sampled_data;
wire [15:0] word = (READ_WAIT == 5) ? sampled_data : late;
always @(posedge clk) begin
	valid <= state == READ && read_done;
	if (state == READ && wait_counter == 14'(READ_WAIT - 2)) q_reg[31:16] <= word;
	if (state == READ && read_done) q_reg[15:0] <= word;
end

assign q   = q_reg;
assign ack = state == ACTIVE && wait_counter == 0;

assign sdram_cs_n = 1'b0;                  // the second chip's select is the inverse: it never gets a command
assign {sdram_ras_n, sdram_cas_n, sdram_we_n} = cmd;
assign {sdram_a, sdram_ba} = {a_out, ba_out};
assign sdram_cke  = 1'b1;
assign {sdram_dqmh, sdram_dqml} = 2'b00;
endmodule
`default_nettype wire
