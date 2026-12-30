// SPDX-License-Identifier: MIT
// rtl/mem/segment.vhd and rtl/mem/download_buffer.vhd in SystemVerilog, clock for clock the same. Copyright (c) 2020 Josh Bassett; the MIT
// notice in those two files holds here. In this form no port of another width meets a VHDL entity.
`default_nettype none

// a read-only window on the SDRAM that keeps the last 32-bit word
module segment #(parameter integer ROM_ADDR_WIDTH = 17, ROM_DATA_WIDTH = 16, REGISTER_REQUEST = 0, parameter [23:0] ROM_OFFSET = 24'd0)
(
	input  wire                      reset,
	input  wire                      clk,
	input  wire                      cs,
	input  wire                      oe,
	output wire               [22:0] ctrl_addr,
	output wire                      ctrl_req,
	output wire                      ctrl_hit,
	input  wire                      ctrl_ack,
	input  wire                      ctrl_valid,
	input  wire               [31:0] ctrl_data,
	input  wire [ROM_ADDR_WIDTH-1:0] rom_addr,
	output wire [ROM_DATA_WIDTH-1:0] rom_data
);
localparam integer SHIFT = $clog2(32 / ROM_DATA_WIDTH);
reg         full, pending;
reg  [22:0] pending_addr, cache_addr;
reg  [31:0] cache_data;
always @(posedge clk or posedge reset)
	if (reset) begin
		full    <= 1'b0;
		pending <= 1'b0;
	end else if (ctrl_ack) pending <= 1'b1;
	else if (ctrl_valid) begin
		full    <= 1'b1;
		pending <= 1'b0;
	end
always @(posedge clk) if (!reset) begin
	if (ctrl_ack) pending_addr <= ctrl_addr;
	else if (ctrl_valid) begin
		cache_addr <= pending_addr;
		cache_data <= ctrl_data;
	end
end
assign ctrl_hit  = full && ctrl_addr == cache_addr;
assign ctrl_addr = 23'(rom_addr >> SHIFT) + 23'(ROM_OFFSET >> 2);

// the first word is the highest
wire [31:0] line = ctrl_valid ? ctrl_data : cache_data;
generate if (SHIFT == 0) begin : g_whole
	assign rom_data = (cs && oe) ? line : 32'd0;
end else begin : g_part
	assign rom_data = (cs && oe) ? line[{~rom_addr[SHIFT-1:0]} * ROM_DATA_WIDTH +: ROM_DATA_WIDTH] : {ROM_DATA_WIDTH{1'b0}};
end endgenerate

wire ask = cs && !(pending || ctrl_hit);
generate if (REGISTER_REQUEST == 0) begin : g_direct
	assign ctrl_req = ask;
end else begin : g_staged
	reg req_stage;
	always @(posedge clk or posedge reset)
		if (reset) req_stage <= 1'b0; else req_stage <= ask && !ctrl_ack;
	assign ctrl_req = req_stage;
end endgenerate
endmodule

// four bytes to a word, the first byte highest
module download_buffer #(parameter integer SIZE = 4)
(
	input  wire              reset,
	input  wire              clk,
	input  wire        [7:0] din,
	output reg  [SIZE*8-1:0] dout,
	input  wire              we,
	output reg               valid
);
localparam integer CW = $clog2(SIZE);
reg [CW-1:0] counter;
always @(posedge clk or posedge reset)
	if (reset) begin
		counter <= 0;
		valid   <= 1'b0;
	end else if (we) begin
		counter <= counter + 1'd1;
		valid   <= &counter;
	end
always @(posedge clk) if (we && !reset) dout[{~counter} * 8 +: 8] <= din;
endmodule
`default_nettype wire
