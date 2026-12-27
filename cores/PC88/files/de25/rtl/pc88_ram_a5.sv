// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pc88_ram_a5.sv -- the PC-8801 core's block RAM forms on the DE25-Nano (de25/NOTES.md, "Block RAM")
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

// CONTRACT. One write port, one read port, one clock, zero at power-up. After each clock edge `q` is mem[rdaddress]
// as of that edge, this edge's write included: upstream's `ra <= rdaddress; q = mem[ra]` with an address that is held
// outside, so `ra_next` goes in here. A word written while its address stays on rdaddress shows one edge after the write.
module pc88_ram1w1r #(
	parameter AW = 8,
	parameter DW = 8
) (
	input  wire          clock,
	input  wire [AW-1:0] wraddress,
	input  wire [DW-1:0] data,
	input  wire          wren,
	input  wire [AW-1:0] rdaddress,
	output wire [DW-1:0] q
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] ram_q;
reg [DW-1:0] byp_q = {DW{1'b0}};
reg          byp   = 1'b0;

always @(posedge clock) begin
	if (wren) mem[wraddress] <= data;
	ram_q <= mem[rdaddress];
end

always @(posedge clock) begin
	byp   <= wren & (wraddress == rdaddress);
	byp_q <= data;
end

assign q = byp ? byp_q : ram_q;

endmodule


// The YM2608 rhythm ROM: rtl/sound/OPN/RHYTHM/RHYTHM_ROM.v's ports and timing. There `rden` holds the RAM's own output
// and a register follows it on every clock; here the RAM reads on every clock and the register holds instead.
module RHYTHM_ROM (
	input  wire [12:0] address,
	input  wire        clock,
	input  wire        rden,
	output reg   [7:0] q
);

wire [7:0] ram_q;
reg        rden_d = 1'b0;

a5_spram_sz #(.addr_width(13), .data_width(8), .numwords(8192), .mem_init_file("rtl/sound/OPN/RHYTHM/RHYTHM_ROM.mif"),
	.mem_name("MEM")) rom (.clock(clock), .address(address), .data(8'd0), .enable(1'b1), .wren(1'b0), .q(ram_q), .cs(1'b1));

always @(posedge clock) begin
	rden_d <= rden;
	if (rden_d) q <= ram_q;
end

endmodule

`default_nettype wire
