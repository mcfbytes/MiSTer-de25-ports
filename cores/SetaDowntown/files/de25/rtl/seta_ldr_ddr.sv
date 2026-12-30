// SPDX-License-Identifier: GPL-3.0-or-later
// The ROM loader's reads (rtl/memory/rom_loader.sv, 96 MHz) on this board's DDR port, whose clock is clk_video (48 MHz) all the time:
// the DE10's text switches DDRAM_CLK, which the port here does not take. The port goes to the loader between two of the rotator's writes.
// Both clocks come from one PLL, so the two flags that cross are timed like any other path.
`default_nettype none
module seta_ldr_ddr
(
	input  wire logic        clk, clk_v,
	input  wire logic        active,        // the copy runs: the port is wanted

	input  wire logic        req,           // taken when busy is low
	input  wire logic [27:0] addr,          // from 0x30000000 of the DDR
	output logic             busy = 1'b0,
	output logic             valid = 1'b0,
	output logic      [63:0] rdata,

	output logic             on = 1'b0,     // clk_v: the port is the loader's
	input  wire logic        other_we,      // the rotator's write
	input  wire logic        DDRAM_BUSY,
	output wire logic [28:0] DDRAM_ADDR,
	output logic             DDRAM_RD = 1'b0,
	input  wire logic [63:0] DDRAM_DOUT,
	input  wire logic        DDRAM_DOUT_READY
);
logic        ask = 1'b0, done = 1'b0, done_q = 1'b0;    // each edge is one request, one answer
logic        seen = 1'b0, wait_d = 1'b0, active_v = 1'b0;
logic [24:0] a;

always_ff @(posedge clk) begin
	valid <= 1'b0;
	if (!busy) begin
		if (req) begin a <= addr[27:3]; ask <= ~ask; busy <= 1'b1; end
	end else if (done != done_q) begin
		done_q <= done; valid <= 1'b1;
	end else if (valid) busy <= 1'b0;
end

assign DDRAM_ADDR = {4'b0011, a};
always_ff @(posedge clk_v) begin
	active_v <= active;
	if (!on) on <= active_v && !(other_we && DDRAM_BUSY);   // a held write is not withdrawn
	else if (!active_v && !DDRAM_RD && !wait_d && seen == ask) on <= 1'b0;

	if (on && seen != ask && !DDRAM_RD && !wait_d) begin DDRAM_RD <= 1'b1; seen <= ask; end
	if (DDRAM_RD && !DDRAM_BUSY) begin DDRAM_RD <= 1'b0; wait_d <= 1'b1; end
	if (wait_d && DDRAM_DOUT_READY) begin wait_d <= 1'b0; rdata <= DDRAM_DOUT; done <= ~done; end
end
endmodule
`default_nettype wire
