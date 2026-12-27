// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  laser_ram_a5.sv -- the Laser 310 core's block RAM modules on the DE25-Nano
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

// rtl/sprom.vhd, sprom_wr.vhd, spram.vhd and dpram.vhd by name, parameters and ports, on ram_a5.sv's forms (de25/NOTES.md,
// "Block RAM"). Every read shows its data one clock after the address. A path in init_file starts at the project's root.

module sprom #(
	parameter init_file     = " ",
	parameter widthad_a     = 8,
	parameter width_a       = 8,
	parameter outdata_reg_a = "UNREGISTERED"
) (
	input  wire [widthad_a-1:0] address,
	input  wire                 clock,
	output wire [width_a-1:0]   q
);

generate
	if (outdata_reg_a != "UNREGISTERED") begin : no_oreg
		initial $error("sprom: a registered output is not provided");
	end
endgenerate

a5_spram_sz #(.addr_width(widthad_a), .data_width(width_a), .numwords(2**widthad_a), .mem_init_file(init_file)) ram (
	.clock(clock), .address(address), .data({width_a{1'b0}}), .enable(1'b1), .wren(1'b0), .q(q), .cs(1'b1)
);

endmodule


// The BASIC ROM: written by the menu's Load ROM with the machine in reset, so a read of the word being written never counts.
module sprom_wr #(
	parameter init_file = " ",
	parameter widthad_a = 8,
	parameter width_a   = 8
) (
	input  wire                 clock,
	input  wire [widthad_a-1:0] address,
	output wire [width_a-1:0]   q,
	input  wire                 wr,
	input  wire [widthad_a-1:0] wr_address,
	input  wire [width_a-1:0]   wr_data
);

wire [width_a-1:0] unused;

a5_dpram_difclk #(.addr_width_a(widthad_a), .data_width_a(width_a), .addr_width_b(widthad_a), .data_width_b(width_a),
	.mem_init_file(init_file)) ram (
	.clock0(clock), .address_a(wr_address), .data_a(wr_data), .enable_a(1'b1), .wren_a(wr), .q_a(unused), .cs_a(1'b1),
	.clock1(clock), .address_b(address), .data_b({width_a{1'b0}}), .enable_b(1'b1), .wren_b(1'b0), .q_b(q), .cs_b(1'b1)
);

endmodule


// A write shows its own data, as on the DE10 (NEW_DATA), which Agilex 5 has no one-port RAM for: a register beside it.
// clken gates the write only. Every user ties it to 1.
module spram #(
	parameter addr_width_g = 8,
	parameter data_width_g = 8
) (
	input  wire [addr_width_g-1:0] address,
	input  wire                    clken,
	input  wire                    clock,
	input  wire [data_width_g-1:0] data,
	input  wire                    wren,
	output wire [data_width_g-1:0] q
);

wire [data_width_g-1:0] ram_q;
reg  [data_width_g-1:0] own;
reg                     own_s = 1'b0;

always @(posedge clock) begin
	own   <= data;
	own_s <= wren & clken;
end
assign q = own_s ? own : ram_q;

a5_spram_sz #(.addr_width(addr_width_g), .data_width(data_width_g), .numwords(2**addr_width_g)) ram (
	.clock(clock), .address(address), .data(data), .enable(1'b1), .wren(wren & clken), .q(ram_q), .cs(1'b1)
);

endmodule


// Video RAM. Port A reads and writes, port B reads the old word of a write in the same clock. No Agilex 5 RAM gives both
// answers, so there are two copies, written together. clk_b_i is clk_a_i's net (LASER310_TOP.v) and is not used.
module dpram #(
	parameter addr_width_g = 8,
	parameter data_width_g = 8
) (
	input  wire                    clk_a_i,
	input  wire                    en_a_i,
	input  wire                    we_i,
	input  wire [addr_width_g-1:0] addr_a_i,
	input  wire [data_width_g-1:0] data_a_i,
	output wire [data_width_g-1:0] data_a_o,
	input  wire                    clk_b_i,
	input  wire [addr_width_g-1:0] addr_b_i,
	output reg  [data_width_g-1:0] data_b_o
);

wire we = we_i & en_a_i;

spram #(.addr_width_g(addr_width_g), .data_width_g(data_width_g)) cpu_copy (
	.address(addr_a_i), .clken(1'b1), .clock(clk_a_i), .data(data_a_i), .wren(we), .q(data_a_o)
);

// no `no_rw_check` here: the old word is part of the behaviour
(* ramstyle = "M20K" *) reg [data_width_g-1:0] mem [0:2**addr_width_g-1];
always @(posedge clk_a_i) begin
	if (we) mem[addr_a_i] <= data_a_i;
	data_b_o <= mem[addr_b_i];
end

endmodule

`default_nettype wire
