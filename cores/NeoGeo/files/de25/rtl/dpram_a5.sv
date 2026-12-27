// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  dpram_a5.sv -- rtl/mem/dpram.v's dpram, spram and cpram for Agilex 5 (de25/NOTES.md, "Block RAM")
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

// Inferred M20K in place of altsyncram (its BIDIR_DUAL_PORT is refused on Agilex 5, error 272006). Read data one clock
// after the address, a port's own write read back as new data, contents zero at power-up, as the DE10 form.

// every caller drives both clocks from CLK_48M, so clock_a runs both ports (Agilex 5 has no two-clock form)
module dpram #(parameter ADDRWIDTH=8, DATAWIDTH=8, NUMWORDS=1<<ADDRWIDTH, MEM_INIT_FILE="")
(
	input                      clock_a,
	input      [ADDRWIDTH-1:0] address_a,
	input      [DATAWIDTH-1:0] data_a,
	input                      wren_a,
	output reg [DATAWIDTH-1:0] q_a,

	input                      clock_b,
	input      [ADDRWIDTH-1:0] address_b,
	input      [DATAWIDTH-1:0] data_b,
	input                      wren_b,
	output reg [DATAWIDTH-1:0] q_b
);

generate
	if (MEM_INIT_FILE != "") begin : no_init
		initial $error("dpram (DE25): MEM_INIT_FILE is not supported");
	end
endgenerate

(* ramstyle = "M20K, no_rw_check" *) reg [DATAWIDTH-1:0] mem [0:NUMWORDS-1];
initial begin : zero
	integer i;
	for (i = 0; i < NUMWORDS; i = i + 1) mem[i] = '0;
end

always @(posedge clock_a) begin
	if (wren_a) begin
		mem[address_a] <= data_a;
		q_a <= data_a;
	end
	else q_a <= mem[address_a];
end

always @(posedge clock_a) begin
	if (wren_b) begin
		mem[address_b] <= data_b;
		q_b <= data_b;
	end
	else q_b <= mem[address_b];
end

endmodule

module spram #(parameter ADDRWIDTH=8, DATAWIDTH=8, NUMWORDS=1<<ADDRWIDTH)
(
	input                      clock,
	input      [ADDRWIDTH-1:0] address,
	input      [DATAWIDTH-1:0] data,
	input                      wren,
	output reg [DATAWIDTH-1:0] q
);

(* ramstyle = "M20K, no_rw_check" *) reg [DATAWIDTH-1:0] mem [0:NUMWORDS-1];
initial begin : zero
	integer i;
	for (i = 0; i < NUMWORDS; i = i + 1) mem[i] = '0;
end

always @(posedge clock) begin
	if (wren) begin
		mem[address] <= data;
		q <= data;
	end
	else q <= mem[address];
end

endmodule

// the ROM copy's 1 KB buffer: written 64 bits wide, read 16 bits wide, the low word first
module cpram
(
	input         clock,
	input         reset,

	input         wr,
	input  [63:0] data,

	input         rd,
	output [15:0] q
);

reg [8:0] rdaddress;
reg [6:0] wraddress;

always @(posedge clock) begin
	if(wr) wraddress <= wraddress + 1'd1;
	if(rd) rdaddress <= rdaddress + 1'd1;

	if(wr) rdaddress <= 0;
	if(rd) wraddress <= 0;

	if(reset) begin
		wraddress <= 0;
		rdaddress <= 0;
	end
end

(* ramstyle = "M20K, no_rw_check" *) reg [63:0] mem [0:127];
initial begin : zero
	integer i;
	for (i = 0; i < 128; i = i + 1) mem[i] = '0;
end
reg [63:0] line;
reg  [1:0] word;
always @(posedge clock) begin
	if(wr) mem[wraddress] <= data;
	line <= mem[rdaddress[8:2]];
	word <= rdaddress[1:0];
end
assign q = line[{word, 4'd0} +:16];

endmodule
