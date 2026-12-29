// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sms_ce.sv -- the SMS core's clock enables on the DE25-Nano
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

// SMS.sv's enable generator, state for state, with a hold: while it lasts no enable is given and the count stands, so
// the sequence goes on where it stopped (de25/rtl/pll.sv switches the clocks meanwhile; de25/NOTES.md).

module sms_ce
(
	input  wire clk_sys,
	input  wire hold,             // any domain
	output wire hold_s,           // hold as clk_sys sees it
	output reg  ce_cpu = 1'b0,    // div 15
	output reg  ce_vdp = 1'b0,    // div 5
	output reg  ce_pix = 1'b0,    // div 10
	output reg  ce_sp  = 1'b0     // div 2
);

reg [1:0] hs = 2'b00;
always @(posedge clk_sys) hs <= {hs[0], hold};
assign hold_s = hs[1];

reg [4:0] clkd = 5'd0;
always @(negedge clk_sys) begin
	ce_sp  <= clkd[0] & ~hs[1];
	ce_vdp <= 1'b0;
	ce_pix <= 1'b0;
	ce_cpu <= 1'b0;
	if (!hs[1]) begin
		clkd <= clkd + 5'd1;
		if (clkd == 5'd29) begin
			clkd   <= 5'd0;
			ce_vdp <= 1'b1;
			ce_pix <= 1'b1;
		end else if (clkd == 5'd24) begin
			ce_cpu <= 1'b1;
			ce_vdp <= 1'b1;
		end else if (clkd == 5'd19) begin
			ce_vdp <= 1'b1;
			ce_pix <= 1'b1;
		end else if (clkd == 5'd14) begin
			ce_vdp <= 1'b1;
		end else if (clkd == 5'd9) begin
			ce_cpu <= 1'b1;
			ce_vdp <= 1'b1;
			ce_pix <= 1'b1;
		end else if (clkd == 5'd4) begin
			ce_vdp <= 1'b1;
		end
	end
end

endmodule

`default_nettype wire
