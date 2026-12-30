// SPDX-License-Identifier: GPL-3.0-or-later
// The one DDR port shared by the turned picture's writer and the music player (rtl/ddram.sv). BUSY is real on this board: a
// request stands, unchanged, until the port has taken it, whoever asks next (de25/NOTES.md, "DDR").
`default_nettype none
module mcr3_ddr_a5
(
	input  wire        clk,

	// the picture's writes: f_wr stands until f_busy is low
	input  wire [28:0] f_addr,
	input  wire [63:0] f_data,
	input  wire  [7:0] f_be,
	input  wire        f_wr,
	output wire        f_busy,

	// the side channel: a pulse of s_rd or s_wr, never while s_busy. It goes first; it asks once or twice a line
	input  wire [28:0] s_addr,
	input  wire [63:0] s_data,
	input  wire  [7:0] s_be,
	input  wire  [1:0] s_bc,
	input  wire        s_rd,
	input  wire        s_wr,
	output wire        s_busy,

	input  wire        DDRAM_BUSY,
	output reg   [7:0] DDRAM_BURSTCNT,
	output reg  [28:0] DDRAM_ADDR,
	output reg  [63:0] DDRAM_DIN,
	output reg   [7:0] DDRAM_BE,
	output reg         DDRAM_WE,
	output reg         DDRAM_RD
);
initial {DDRAM_WE, DDRAM_RD} = 2'b00;

reg        q_rd = 1'b0, q_wr = 1'b0;
reg [28:0] q_addr;
reg [63:0] q_data;
reg  [7:0] q_be;
reg  [1:0] q_bc;
wire       q_v  = q_rd | q_wr;
wire       free = ~(DDRAM_WE | DDRAM_RD) | ~DDRAM_BUSY;   // the port's register is empty or empties now

assign f_busy = ~free | q_v;
assign s_busy = q_v | s_rd | s_wr;

always @(posedge clk) begin
	if (free) begin
		DDRAM_WE <= q_v ? q_wr : f_wr;
		DDRAM_RD <= q_rd;
	end
	if (s_rd | s_wr) {q_rd, q_wr} <= {s_rd, s_wr};
	else if (free)   {q_rd, q_wr} <= 2'b00;
end
always @(posedge clk) begin
	if (free) begin
		DDRAM_ADDR     <= q_v ? q_addr : f_addr;
		DDRAM_DIN      <= q_v ? q_data : f_data;
		DDRAM_BE       <= q_v ? q_be : f_be;
		DDRAM_BURSTCNT <= q_rd ? {6'd0, q_bc} : 8'd1;
	end
	if (s_rd | s_wr) begin
		q_addr <= s_addr;
		q_data <= s_data;
		q_be   <= s_be;
		q_bc   <= s_bc;
	end
end
endmodule
`default_nettype wire
