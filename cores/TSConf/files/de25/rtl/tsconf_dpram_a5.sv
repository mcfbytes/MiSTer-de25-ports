// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  tsconf_dpram_a5.sv -- rtl/dram/dpram.v (an altsyncram) on the DE25-Nano, for the TSConf core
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

// rtl/dram/dpram.v by name and ports, one clock, read data one clock after the address, inferred on M20K (de25/NOTES.md, "Block RAM").
// Contents are 0, or a $readmemh file, its path from the project's root.
//   TWO_WRITERS 0   port A writes and port B reads. B gets the OLD word when A writes it in the same clock: the caches need
//                   that, and ZX81's dpram_a5.sv and the framework's a5_tdp leave it undefined. data_b, wren_b: unused; q_a is 0.
//   TWO_WRITERS 1   both ports read and write; a port reads back its own write, a word met by the other port's is undefined.
module dpram #(
	parameter DATAWIDTH     = 8,
	parameter ADDRWIDTH     = 8,
	parameter NUMWORDS      = 1<<ADDRWIDTH,
	parameter MEM_INIT_FILE = "",
	parameter TWO_WRITERS   = 0
) (
	input  wire                 clock,

	input  wire [ADDRWIDTH-1:0] address_a,
	input  wire [DATAWIDTH-1:0] data_a,
	input  wire                 wren_a,
	output wire [DATAWIDTH-1:0] q_a,

	input  wire [ADDRWIDTH-1:0] address_b,
	input  wire [DATAWIDTH-1:0] data_b,      // open where there is one writer, which does not read it
	input  wire                 wren_b,
	output wire [DATAWIDTH-1:0] q_b
);

generate
if (TWO_WRITERS == 0) begin : g_one
	(* ramstyle = "M20K" *) reg [DATAWIDTH-1:0] mem [0:NUMWORDS-1];
	reg [DATAWIDTH-1:0] qb;

	if (MEM_INIT_FILE == "") begin : g_zero
		integer i;
		initial for (i = 0; i < NUMWORDS; i = i + 1) mem[i] = {DATAWIDTH{1'b0}};
	end else begin : g_file
		initial $readmemh(MEM_INIT_FILE, mem);
	end

	always @(posedge clock) begin
		if (wren_a) mem[address_a] <= data_a;
		qb <= mem[address_b];
	end

	assign q_a = {DATAWIDTH{1'b0}};
	assign q_b = qb;
end else begin : g_two
	// the text of the Minimig port's dpram, which runs on the board
	(* ramstyle = "M20K, no_rw_check" *) reg [DATAWIDTH-1:0] mem [0:NUMWORDS-1];
	reg [DATAWIDTH-1:0] qa, qb;

	if (MEM_INIT_FILE == "") begin : g_zero
		integer i;
		initial for (i = 0; i < NUMWORDS; i = i + 1) mem[i] = {DATAWIDTH{1'b0}};
	end else begin : g_file
		initial $readmemh(MEM_INIT_FILE, mem);
	end

	always @(posedge clock) begin
		if (wren_a) begin
			mem[address_a] <= data_a;
			qa <= data_a;
		end
		else qa <= mem[address_a];
	end

	always @(posedge clock) begin
		if (wren_b) begin
			mem[address_b] <= data_b;
			qb <= data_b;
		end
		else qb <= mem[address_b];
	end

	assign q_a = qa;
	assign q_b = qb;
end
endgenerate

endmodule

`default_nettype wire
