// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  sharpmz_ram_a5.sv -- the SharpMZ core's RAMs as Agilex 5 builds them (de25/NOTES.md, "Block RAM")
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

// The inferred core behind de25/rtl/sharpmz_ram_a5.vhd: one clock, two ports that read and write. A port reads its own
// new data; reading the byte the other port writes in that clock is "don't care", as in upstream's altsyncram.
module sharpmz_a5_tdp #(
	parameter AW       = 8,
	parameter DW       = 8,
	parameter CONTENTS = 0             // 0 zeros, 1-5 a file below, anything else stops the build
) (
	input  wire          clk,
	input  wire          en_a,
	input  wire [AW-1:0] addr_a,
	input  wire [DW-1:0] d_a,
	input  wire          we_a,
	output wire [DW-1:0] q_a,
	input  wire          en_b,
	input  wire [AW-1:0] addr_b,
	input  wire [DW-1:0] d_b,
	input  wire          we_b,
	output wire [DW-1:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
integer i;

// The .hex files are upstream's .mif files, one byte a line for every address (tb/de25/sharpmz_copies.py makes and checks them).
generate
	if (CONTENTS == 0) begin : g_zero
		initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;
	end
	else if (CONTENTS == 1 && AW == 16) begin : g_mainmemory
		initial $readmemh("de25/rtl/init/combined_mainmemory.hex", mem);
	end
	else if (CONTENTS == 2 && AW == 17) begin : g_mrom
		initial $readmemh("de25/rtl/init/combined_mrom.hex", mem);
	end
	else if (CONTENTS == 3 && AW == 15) begin : g_cgrom
		initial $readmemh("de25/rtl/init/combined_cgrom.hex", mem);
	end
	else if (CONTENTS == 4 && AW == 13) begin : g_keymap
		initial $readmemh("de25/rtl/init/combined_keymap.hex", mem);
	end
	else if (CONTENTS == 5 && AW == 9) begin : g_ascii
		initial $readmemh("de25/rtl/init/ascii_conv.hex", mem);
	end
	else begin : g_unknown
		initial $error("sharpmz_a5_tdp: no contents for this init_file and size (de25/rtl/sharpmz_ram_a5.vhd)");
	end
endgenerate

reg [DW-1:0] raw_a = 0, raw_b = 0;

always @(posedge clk) begin
	if (we_a & en_a) begin
		mem[addr_a] <= d_a;
		raw_a <= d_a;
	end
	else raw_a <= mem[addr_a];
end

always @(posedge clk) begin
	if (we_b & en_b) begin
		mem[addr_b] <= d_b;
		raw_b <= d_b;
	end
	else raw_b <= mem[addr_b];
end

// A RAM with an enable inside is not inferred: the array reads on every clock, and the word of the last enabled clock
// is held here. An enable tied to 1 leaves nothing of this (its register starts at the value it keeps).
reg          was_a = 1'b1, was_b = 1'b1;
reg [DW-1:0] hold_a = 0,   hold_b = 0;

always @(posedge clk) begin
	was_a <= en_a;
	was_b <= en_b;
	if (was_a) hold_a <= raw_a;
	if (was_b) hold_b <= raw_b;
end

assign q_a = was_a ? raw_a : hold_a;
assign q_b = was_b ? raw_b : hold_b;

endmodule


// In place of rtl/wd1793_mem.v (an altsyncram): upstream's name, parameters and ports around the framework's a5_tdp.
// Both users have a full power of two words and no init file (sector table 4096 x 57, Quick Disk buffer 1024 x 8).
module wd1793_mem #(parameter DATAWIDTH=8, ADDRWIDTH=8, NUMWORDS=1<<ADDRWIDTH, MEM_INIT_FILE="")
(
	input  wire                 clock,

	input  wire [ADDRWIDTH-1:0] address_a,
	input  wire [DATAWIDTH-1:0] data_a,
	input  wire                 wren_a,
	output wire [DATAWIDTH-1:0] q_a,

	input  wire [ADDRWIDTH-1:0] address_b,
	input  wire [DATAWIDTH-1:0] data_b,
	input  wire                 wren_b,
	output wire [DATAWIDTH-1:0] q_b
);

a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1), .BSIZE(DATAWIDTH)) ram
(
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);

endmodule

`default_nettype wire
