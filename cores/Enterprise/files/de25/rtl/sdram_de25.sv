// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sdram_de25.sv -- the Enterprise's SDRAM controller for the DE25-Nano (de25/README.md)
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

`default_nettype none

// Takes the place of rtl/sdram.v, with its name and ports: single words, CL2, 96 MHz in step with the 32 MHz machine.
// The schedule, its margins and the chip's figures are in de25/NOTES.md, "SDRAM". Requests must be 9 clocks apart.

module sdram
(
	input  wire       clock,       // 96 MHz
	output reg        ready = 0,

	input  wire       reset,       // active low: the PLLs run and nobody asks for a restart
	input  wire       refen,       // the controller refreshes by itself, and once more as this ends: the CPU has no refresh
	input  wire       rfsh,        // a refresh at its falling edge
	input  wire       rd,          // a read, and a write, at their rising edges
	input  wire       wr,
	input  wire[24:0] a,           // bank 24:23, column 22:13, row 12:0, as upstream has them
	input  wire[15:0] d,
	output reg [15:0] q = 0,       // 0, a NOP, is what the Z80 runs on during the start-up copy

	output wire       dramCs,
	output wire       dramWe,
	output wire       dramRas,
	output wire       dramCas,
	output reg [ 1:0] dramDQM = 2'b11,
	inout  wire[15:0] dramDQ,
	output reg [ 1:0] dramBA = 0,
	output reg [12:0] dramA = 0
);

localparam NOP = 4'b0111, ACT = 4'b0011, RD = 4'b0101, WR = 4'b0100, PRE = 4'b0010, REF = 4'b0001, LMR = 4'b0000;

reg [3:0] cmd = NOP;
assign { dramCs, dramRas, dramCas, dramWe } = cmd;

// registers at the pads, loaded in every clock: an enable here cannot go into the I/O cell
reg [15:0] dq_in = 0;
(* preserve *) reg [15:0] dq_out = 0;     // the upper byte is constant, and its pins need output registers too
reg        dq_oe = 0;
assign dramDQ = dq_oe ? dq_out : 16'bZ;

reg        rst_d = 0, ref_d = 0;           // reset, refen
reg        rdd = 0, wrd = 0, rfd = 0;      // rd, wr, rfsh one clock ago
reg        prd = 0, pwr = 0, prf = 0;      // a read, a write, a refresh waits
reg        isrd = 0, iswr = 0;             // what the open slot does
reg [ 2:0] t = 0;                          // the slot: ACTIVE or REFRESH at 0, then 1 to 7
reg [ 9:0] age = 0;                        // clocks since the last refresh
reg [14:0] ini = 0;                        // the start-up
reg [24:0] ra = 0;
reg [ 7:0] wd = 0;

always @(posedge clock) begin
	dq_in  <= dramDQ;
	dq_out <= { 8'd0, wd };
	dq_oe  <= 0;

	cmd     <= NOP;
	dramDQM <= 2'b11;
	dramBA  <= 0;
	dramA   <= 0;

	rst_d <= reset;
	ref_d <= refen;
	rdd   <= rd;
	wrd   <= wr;
	rfd   <= rfsh;
	if (~&age) age <= age + 1'd1;

	if (!rst_d) begin
		ini   <= 0;
		ready <= 0;
		t     <= 0;
		{ prd, pwr, prf, isrd, iswr } <= 0;
	end
	else if (!ready) begin
		// 200 us without a command, PRECHARGE ALL, 8 refreshes, LOAD MODE (CL2, burst 1, BA 0), each 8 clocks apart
		ini <= ini + 1'd1;
		if (ini == 19200) begin cmd <= PRE; dramA[10] <= 1; end
		if (ini >= 19208 && ini <= 19264 && ini[2:0] == 0) cmd <= REF;
		if (ini == 19272) begin cmd <= LMR; dramA <= 13'h220; end
		if (ini == 19280) ready <= 1;
	end
	else begin
		if (t != 0) t <= t + 1'd1;             // 7 goes to 0: a slot is 8 clocks
		else if (prd | pwr) begin
			cmd    <= ACT;
			dramBA <= ra[24:23];
			dramA  <= ra[12:0];
			t      <= 1;
			isrd   <= prd;
			iswr   <= ~prd;
			if (prd) prd <= 0; else pwr <= 0;
		end
		else if (prf) begin
			cmd  <= REF;
			prf  <= 0;
			age  <= 0;
			t    <= 1;
			isrd <= 0;
			iswr <= 0;
		end

		if (t == 2 && (isrd | iswr)) begin     // 2 clocks after ACTIVE; A12, A11 and A10 are 0
			cmd     <= isrd ? RD : WR;
			dramBA  <= ra[24:23];
			dramA   <= { 3'b000, ra[22:13] };
			dramDQM <= 0;
			dq_oe   <= iswr;
		end
		if (t == 5 && (isrd | iswr)) begin cmd <= PRE; dramA[10] <= 1; end
		if (t == 6 && isrd) q <= dq_in;        // the DQ register took the word 3 clocks after READ

		// after the clears above, so that a new request wins
		if (rd & ~rdd) begin prd <= 1; ra <= a; end
		if (wr & ~wrd) begin pwr <= 1; ra <= a; wd <= d[7:0]; end
		if (~rfsh & rfd) prf <= 1;
		// every 7.5 us (the chip wants 7.8), and as refen ends, unless one has just been. !prf: or it would start two
		if (ref_d && !prf && (age > 720 || !refen && age > 64)) prf <= 1;
	end
end

endmodule

`default_nettype wire
