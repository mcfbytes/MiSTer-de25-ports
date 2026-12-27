// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  apple2_ram_a5.sv -- two of the core's RAMs as Agilex 5 builds them (de25/NOTES.md, "Block RAM")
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

// In place of rtl/dpram.vhd (an altsyncram). The names, the order of the parameters and the ports are upstream's.
// Apple-II.sv drives both clocks with clk_sys and holds the enables constant, so clock_b and the enables are not used.
module dpram #(
	parameter addr_width_g = 8,
	parameter data_width_g = 8
) (
	input  wire [addr_width_g-1:0] address_a,
	input  wire [addr_width_g-1:0] address_b,
	input  wire                    clock_a,
	input  wire                    clock_b,
	input  wire [data_width_g-1:0] data_a,
	input  wire [data_width_g-1:0] data_b,
	input  wire                    enable_a,
	input  wire                    enable_b,
	input  wire                    wren_a,
	input  wire                    wren_b,
	output wire [data_width_g-1:0] q_a,
	output wire [data_width_g-1:0] q_b
);

a5_tdp #(.ABITS(addr_width_g), .BYTES(1), .BSIZE(data_width_g)) ram (
	.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);

endmodule


// In place of rtl/woz/woz_bram.sv, with one more port: CE. Upstream stops this RAM's clock; here the clock runs, and CE is
// high on the edges upstream's clock would have had. A RAM with an enable inside is not inferred, so it is kept outside:
// a write needs CE, and each output shows the RAM's word after an enabled edge and holds it over the others.
// A read of the word the other port writes in that clock is undefined in this RAM: it gets the new word (de25/NOTES.md).
module woz_bram #(
	parameter width_a   = 8,
	parameter widthad_a = 10,
	parameter init_file = "",     // upstream never sets it
	parameter FWD       = 1       // 0: no forwarding, for the benches only
) (
	input  wire                 CE,
	input  wire                 clock_a,
	input  wire                 wren_a,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	output wire [width_a-1:0]   q_a,

	input  wire                 clock_b,     // the same clock as clock_a
	input  wire                 wren_b,
	input  wire [widthad_a-1:0] address_b,
	input  wire [width_a-1:0]   data_b,
	output wire [width_a-1:0]   q_b
);

wire [width_a-1:0] ram_a, ram_b;
reg  [width_a-1:0] hold_a, hold_b;
reg                ce_d = 1'b0;
wire               we_a = wren_a & CE;
wire               we_b = wren_b & CE;

a5_tdp #(.ABITS(widthad_a), .BYTES(1), .BSIZE(width_a)) ram (
	.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .wren_a(we_a), .byteena_a(1'b1), .q_a(ram_a),
	.address_b(address_b), .data_b(data_b), .wren_b(we_b), .byteena_b(1'b1), .q_b(ram_b)
);

// the other port's write to the word this port reads, one clock on
reg                fwd_a = 1'b0, fwd_b = 1'b0;
reg  [width_a-1:0] new_a, new_b;
wire               same  = (FWD != 0) && (address_a == address_b);
wire [width_a-1:0] now_a = fwd_a ? new_a : ram_a;
wire [width_a-1:0] now_b = fwd_b ? new_b : ram_b;

always @(posedge clock_a) begin
	fwd_a <= same & we_b & ~we_a;
	fwd_b <= same & we_a & ~we_b;
	new_a <= data_b;
	new_b <= data_a;
	ce_d  <= CE;
	if (ce_d) begin
		hold_a <= now_a;
		hold_b <= now_b;
	end
end
assign q_a = ce_d ? now_a : hold_a;
assign q_b = ce_d ? now_b : hold_b;

endmodule

`default_nettype wire
