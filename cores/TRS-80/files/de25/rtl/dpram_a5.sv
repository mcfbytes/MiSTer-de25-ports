// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  dpram_a5.sv -- the TRS-80 core's two-port RAM on the DE25-Nano (Agilex 5)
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

// rtl/dpram.v by name, parameters and ports, in M20K. One clock: b_clk is a_clk's net in every use. A port reads its own
// new data. The other port's write of that clock reads as the old word with 10 address bits (the video RAM), else undefined.
module dpram #(
	parameter DATA = 72,
	parameter ADDR = 10
) (
	input  wire             a_clk,
	input  wire             a_wr,
	input  wire [ADDR-1:0]  a_addr,
	input  wire [DATA-1:0]  a_din,
	output wire [DATA-1:0]  a_dout,

	input  wire             b_clk,
	input  wire             b_wr,
	input  wire [ADDR-1:0]  b_addr,
	input  wire [DATA-1:0]  b_din,
	output wire [DATA-1:0]  b_dout
);

generate
if (ADDR != 10) begin : g_dc
	a5_tdp #(.ABITS(ADDR), .BYTES(1), .BSIZE(DATA)) ram (
		.clock(a_clk),
		.address_a(a_addr), .data_a(a_din), .wren_a(a_wr), .byteena_a(1'b1), .q_a(a_dout),
		.address_b(b_addr), .data_b(b_din), .wren_b(b_wr), .byteena_b(1'b1), .q_b(b_dout)
	);
end else begin : g_old
	// the SNES port's snes_a5_tdp, OLD=1: writes land a clock late and are forwarded meanwhile
	(* ramstyle = "M20K, no_rw_check" *) reg [DATA-1:0] mem [0:2**ADDR-1];
	reg [DATA-1:0] qa_raw = 0, qb_raw = 0, fa = 0, fb = 0;
	reg            sa = 0, sb = 0;
	reg [ADDR-1:0] pa_addr = 0, pb_addr = 0;
	reg [DATA-1:0] pa_d = 0, pb_d = 0;
	reg            pa_we = 0, pb_we = 0;
	wire           pa_lands = pa_we && !(pb_we && pb_addr == pa_addr);

	assign a_dout = sa ? fa : qa_raw;
	assign b_dout = sb ? fb : qb_raw;

	always @(posedge a_clk) begin
		pa_we <= a_wr; pa_addr <= a_addr; pa_d <= a_din;
		pb_we <= b_wr; pb_addr <= b_addr; pb_d <= b_din;
	end

	always @(posedge a_clk) begin
		if (pa_lands) mem[pa_addr] <= pa_d;
		qa_raw <= mem[a_addr];
		sa <= 1'b1;
		if (a_wr)                                fa <= a_din;
		else if (pb_we && pb_addr == a_addr)     fa <= pb_d;
		else if (pa_we && pa_addr == a_addr)     fa <= pa_d;
		else                                     sa <= 1'b0;
	end

	always @(posedge a_clk) begin
		if (pb_we) mem[pb_addr] <= pb_d;
		qb_raw <= mem[b_addr];
		sb <= 1'b1;
		if (b_wr)                                fb <= b_din;
		else if (pb_we && pb_addr == b_addr)     fb <= pb_d;
		else if (pa_we && pa_addr == b_addr)     fb <= pa_d;
		else                                     sb <= 1'b0;
	end
end
endgenerate

endmodule

`default_nettype wire
