// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  m1_rom.sv -- the Z80's program ROM from SDRAM on the DE25-Nano (de25/NOTES.md, "M1")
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

// The DE10 reads M1 from HPS DDR when the Z80's RD falls. DDR is too slow for that here, so a cartridge's M1 is in
// SDRAM, and its 8-byte line is asked for as soon as the Z80 puts the address out, half a T-state before RD.
module m1_rom
(
	input             clk,          // CLK_96M
	input             clk_sys,      // CLK_48M, its edges on clk's
	input             nRESET,
	input             enable,       // cartridge systems

	input             z80_cen,      // CLK_EN_4M_P: the Z80's address changes on the clk_sys edge that ends it
	input             nMREQ,
	input             t1,           // the Z80 is in the first T state of a bus cycle, with that cycle's address out
	input             nSDROM,
	input             rom_rd,       // the Z80 reads the ROM area
	input      [18:0] addr,
	output reg  [7:0] dout,
	output reg        nWAIT,

	input             cen_68k,      // CLK_EN_68K_P
	output            z_gate,
	output reg        z_req,
	output reg [18:1] z_addr,
	input             z_ack,
	input      [63:0] z_data
);

initial begin z_req = 0; nWAIT = 1; end

// one clk in eight, the third after the clk_sys edge on which the 68000's AS can fall
reg       cen68_d = 0, cen68_dd = 0;
reg [2:0] g = 0;
always @(posedge clk_sys) cen68_d <= cen_68k;
always @(posedge clk) begin
	cen68_dd <= cen68_d;
	g        <= (cen68_d & ~cen68_dd) ? 3'd2 : g + 1'd1;
end
assign z_gate = (g == 3'd3);

// The Z80's outputs have two clk to settle (the DE10's multicycle), so each is sampled on the second or later
reg        new_t = 0, new_1 = 0, new_2 = 0;
reg        rd_1 = 0, rd_2 = 0, rd_3 = 0;
reg [18:0] a = 0;
reg        look = 0;
reg        ok = 0;              // z_addr's line is the one in z_data, or on its way
always @(posedge clk_sys) new_t <= z80_cen;

wire busy = (z_req != z_ack);
wire hit  = ok & (z_addr[18:3] == a[18:3]);

always @(posedge clk) begin
	new_1 <= new_t;
	new_2 <= new_1;
	rd_1  <= rom_rd;
	if (rd_1 == rom_rd) rd_2 <= rd_1;
	rd_3  <= rd_2;

	// a new bus cycle, or a read itself; a long opcode fetch's last T states still show the refresh address
	if ((new_1 & ~new_2 & nMREQ & t1 & ~nSDROM) | (rd_2 & ~rd_3)) begin
		a    <= addr;
		look <= 1;
	end
	else if (look & (hit | ~busy)) begin
		look <= 0;
		if (~hit) begin
			z_addr <= a[18:1];
			z_req  <= ~z_req;
			ok     <= 1;
		end
	end

	nWAIT <= ~(rd_2 & (~rd_3 | look | busy | ~hit));
	dout  <= z_data[{a[2:0], 3'd0} +:8];

	if (~nRESET | ~enable) begin
		look  <= 0;
		ok    <= 0;
		nWAIT <= 1;
	end
end

endmodule
