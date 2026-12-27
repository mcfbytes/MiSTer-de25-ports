// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  x68k_video_clock_a5.sv -- the scan-out clock on the DE25-Nano (de25/NOTES.md, "Clocks")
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

// rtl/VIDEO/x68k_video_clock.sv's module, mode rules and handshake. The DE10 writes the mode's rate into one PLL; no
// core IOPLL can be retuned here, so four fixed outputs run at the four rates and the family picks one of them.
module x68k_video_clock (
	input  wire       refclk,      // PLL_REFCLK: BF23, never trimmed
	input  wire       refrst,      // PLL_REFRST
	input  wire       clk_fab,     // CLK_50M: its first edges are the fabric's release
	input  wire       casc_ref,    // the core pll's outclk_3
	input  wire       casc_rst,    // the core IOPLL's own reset
	input  wire       casc_permit, // the core pll's locked: the cascaded PLL calibrates after it
	input  wire       mgmt_clk,
	input  wire       reset_n,
	input  wire [3:0] mode,
	input  wire       v60,
	output wire       clk_video,
	output reg        ready = 1'b0,
	output reg  [3:0] active_mode = 4'd0
);

// family 0: 31 kHz, 1: 15 and 24 kHz, 2: 768 dots, 3: 31 kHz at 60 Hz, as the DE10's
wire clk_31k, clk_15k, clk_768, clk_v60, lock_casc, lock_31k, lock_v60;
de25_pll_vid      pll_vid     (.refclk(casc_ref), .rst(casc_rst), .permit_cal(casc_permit), .outclk_0(clk_15k),
                               .outclk_1(clk_768), .locked(lock_casc));
de25_pll_vid_alt  pll_vid_alt (.refclk(refclk), .rst(refrst), .outclk_0(clk_31k), .locked(lock_31k));
de25_pll_vid_alt2 pll_vid_alt2(.refclk(refclk), .rst(refrst), .outclk_0(clk_v60), .locked(lock_v60));

// The selector's enable opens on CLK_50M's second edge.
reg [1:0] rel = 2'b00;
always @(posedge clk_fab) rel <= {rel[0], 1'b1};

reg [1:0] target = 2'd0;
de25_clkmux4 sel_vid(.inclk0x(clk_31k), .inclk1x(clk_15k), .inclk2x(clk_768), .inclk3x(clk_v60), .clkselect(target),
	.ena(rel[1]), .outclk(clk_video));

function automatic [1:0] family(input [3:0] m, input boost);
	if (m[1:0] == 2'd3) family = 2'd2;
	else if (!m[2]) family = 2'd1;
	else family = boost ? 2'd3 : 2'd0;
endfunction

(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS", preserve *) reg [1:0] lock_sync = 2'b00;
reg  [4:0] candidate = 5'd0, applied = 5'd0;
reg  [5:0] quiet = 6'd0;
reg  [1:0] state = 2'd0;
reg [11:0] settle = 12'd0;
reg        valid = 1'b0;
localparam [1:0] IDLE = 2'd0, GAP = 2'd1, SETTLE = 2'd2;
wire [4:0] request = {v60, mode};

always @(posedge mgmt_clk) begin
	lock_sync <= {lock_sync[0], lock_casc & lock_31k & lock_v60};
	if (!reset_n) begin
		ready <= 1'b0;
		state <= IDLE;
		quiet <= 6'd0;
		settle <= 12'd0;
		candidate <= 5'd0;
		applied <= 5'd0;
		active_mode <= 4'd0;
		valid <= 1'b0;
		lock_sync <= 2'b00;
	end
	else begin
		if (request != candidate) begin
			candidate <= request;
			quiet <= 6'd0;
		end
		else if (!(&quiet)) quiet <= quiet + 1'b1;
		if (request != applied || !lock_sync[1]) ready <= 1'b0;
		case (state)
			// the select changes with ready low, and only once every rate runs: no switch away from a stopped clock
			IDLE: if (&quiet && candidate == request && lock_sync[1] && (!valid || request != applied)) begin
				ready <= 1'b0;
				applied <= request;
				active_mode <= mode;
				target <= family(mode, v60);
				valid <= 1'b1;
				state <= GAP;
			end
			else if (valid && request == applied) begin
				if (lock_sync[1]) ready <= 1'b1;
				else begin
					settle <= 12'd0;
					state <= SETTLE;
				end
			end
			GAP: begin
				settle <= 12'd0;
				state <= SETTLE;
			end
			SETTLE: begin
				if (!lock_sync[1]) settle <= 12'd0;
				else if (&settle) state <= IDLE;
				else settle <= settle + 1'b1;
			end
			default: state <= IDLE;
		endcase
	end
end

endmodule

`default_nettype wire
