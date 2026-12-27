// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  gb_ram_a5.sv -- the Game Boy core's block RAMs on the DE25-Nano (Agilex 5)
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

// tb/de25/gb_ram.sh defines GB_A5_RDW_X: an array read of a word written in that clock then reads X.
`ifdef GB_A5_RDW_X
`define A5_RAW(hit, w, v) ((hit) ? {w{1'bx}} : (v))
`else
`define A5_RAW(hit, w, v) (v)
`endif

// In place of rtl/dpram.vhd (altsyncram): inferred M20K, no_rw_check, with the DE10's read-during-write answers in
// logic around the array (de25/NOTES.md, "Block RAM"). One module per use; dpram keeps its DE10 name and ports.

// Two ports, one clock. A port reads its own new data; the other port's write in that clock is undefined, as on the DE10.
module gb_a5_tdp #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clk,
	input  wire [AW-1:0] addr_a,
	input  wire [DW-1:0] d_a,
	input  wire          we_a,
	output wire [DW-1:0] q_a,
	input  wire [AW-1:0] addr_b,
	input  wire [DW-1:0] d_b,
	input  wire          we_b,
	output wire [DW-1:0] q_b
);

(* ramstyle = "no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] qa_raw = 0, qb_raw = 0, fa = 0, fb = 0;
reg          sa = 0, sb = 0;
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;

always @(posedge clk) begin
	if (we_a) mem[addr_a] <= d_a;
	qa_raw <= `A5_RAW(we_a || (we_b && addr_b == addr_a), DW, mem[addr_a]);
	sa <= we_a;
	fa <= d_a;
end

always @(posedge clk) begin
	if (we_b) mem[addr_b] <= d_b;
	qb_raw <= `A5_RAW(we_b || (we_a && addr_a == addr_b), DW, mem[addr_b]);
	sb <= we_b;
	fb <= d_b;
end

assign q_a = sa ? fa : qa_raw;
assign q_b = sb ? fb : qb_raw;

endmodule


// OAM and the MBC7/TAMA save RAM: both ports on clk_sys. clock_b is the same clock and is not used.
module dpram #(
	parameter addr_width = 8,
	parameter data_width = 8
) (
	input  wire                  clock_a,
	input  wire [addr_width-1:0] address_a,
	input  wire [data_width-1:0] data_a,
	input  wire                  wren_a,
	output wire [data_width-1:0] q_a,
	input  wire                  clock_b,
	input  wire [addr_width-1:0] address_b,
	input  wire [data_width-1:0] data_b,
	input  wire                  wren_b,
	output wire [data_width-1:0] q_b
);

gb_a5_tdp #(.AW(addr_width), .DW(data_width)) ram (
	.clk(clock_a),
	.addr_a(address_a), .d_a(data_a), .we_a(wren_a), .q_a(q_a),
	.addr_b(address_b), .d_b(data_b), .we_b(wren_b), .q_b(q_b)
);

endmodule


// Video, work and zero-page RAM. On the DE10 port A runs on the gated clock clk_sys & ce_cpu; here ce_a enables its
// write, and its read data are held between enables, as the stopped clock held them.
module gb_a5_dpram_ce #(
	parameter addr_width = 8,
	parameter data_width = 8
) (
	input  wire                  clock,
	input  wire                  ce_a,
	input  wire [addr_width-1:0] address_a,
	input  wire [data_width-1:0] data_a,
	input  wire                  wren_a,
	output wire [data_width-1:0] q_a,
	input  wire [addr_width-1:0] address_b,
	input  wire [data_width-1:0] data_b,
	input  wire                  wren_b,
	output wire [data_width-1:0] q_b
);

wire [data_width-1:0] q;
reg  [data_width-1:0] hold = 0;
reg                   ce_q = 0;

gb_a5_tdp #(.AW(addr_width), .DW(data_width)) ram (
	.clk(clock),
	.addr_a(address_a), .d_a(data_a), .we_a(wren_a & ce_a), .q_a(q),
	.addr_b(address_b), .d_b(data_b), .we_b(wren_b), .q_b(q_b)
);

always @(posedge clock) begin
	ce_q <= ce_a;
	if (ce_q) hold <= q;
end
assign q_a = ce_q ? q : hold;

endmodule


// One write port and one read port, each on its own clock (the SGB border tiles).
module gb_a5_sdp #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          wclk,
	input  wire [AW-1:0] wa,
	input  wire          we,
	input  wire [DW-1:0] d,
	input  wire          rclk,
	input  wire [AW-1:0] ra,
	output reg  [DW-1:0] q
);

(* ramstyle = "no_rw_check" *) reg [DW-1:0] tiles [0:2**AW-1];
integer i;

initial begin
	for (i = 0; i < 2**AW; i = i + 1) tiles[i] = 0;
	q = 0;
end

always @(posedge wclk) if (we) tiles[wa] <= d;
always @(posedge rclk) q <= tiles[ra];

endmodule


// The GBC colour table: 32768 x 24 with the DE10's .mif, read on clk_vid, loaded on clk_sys.
module gb_a5_color_lut
(
	input  wire        clock_a,
	input  wire [14:0] address_a,
	output reg  [23:0] q_a,
	input  wire        clock_b,
	input  wire [14:0] address_b,
	input  wire [23:0] data_b,
	input  wire        wren_b
);

(* ramstyle = "no_rw_check", ram_init_file = "rtl/lcd_color_lut.mif" *) reg [23:0] lut [0:32767];

always @(posedge clock_b) if (wren_b) lut[address_b] <= data_b;
always @(posedge clock_a) q_a <= lut[address_a];

endmodule


// The boot ROMs: 4096 bytes with the DE10's .mif. A 16-bit download word is written as two bytes in two clocks, low
// byte first; download strobes are at least 5 clocks apart (MISTER_OCRAM_FIO_GAP) and the CPU is in reset.
module gb_a5_boot_rom
(
	input  wire        clock,
	input  wire [11:0] address_a,
	output reg   [7:0] q_a,
	input  wire [10:0] address_b,
	input  wire        wren_b,
	input  wire [15:0] data_b
);

(* ramstyle = "no_rw_check", ram_init_file = "BootROMs/cgb_boot.mif" *) reg [7:0] rom [0:4095];
reg        hi_we = 0;
reg [10:0] hi_a = 0;
reg  [7:0] hi_d = 0;

always @(posedge clock) begin
	hi_we <= wren_b & ~hi_we;
	hi_a  <= address_b;
	hi_d  <= data_b[15:8];
	if (wren_b | hi_we) rom[hi_we ? {hi_a, 1'b1} : {address_b, 1'b0}] <= hi_we ? hi_d : data_b[7:0];
	q_a <= rom[address_a];
end

endmodule

`undef A5_RAW
`default_nettype wire
