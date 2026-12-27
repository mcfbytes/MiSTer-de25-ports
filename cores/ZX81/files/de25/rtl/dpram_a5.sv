// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  dpram_a5.sv -- MiSTer's one-clock two-port `dpram` (an altsyncram) on the DE25-Nano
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

// rtl/dpram.v by name, ports and parameters (DATAWIDTH first) on ram_a5.sv's M20K forms; read data one clock after the address.
// With a MEM_INIT_FILE one port writes and the other reads: INIT_WR names the writing port, whose q is 0 (de25/NOTES.md).
module dpram #(
	parameter DATAWIDTH     = 8,
	parameter ADDRWIDTH     = 8,
	parameter NUMWORDS      = 1<<ADDRWIDTH,
	parameter MEM_INIT_FILE = "",
	parameter INIT_WR       = "B"
) (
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

generate
if (MEM_INIT_FILE == "") begin : g_ram
	a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1), .BSIZE(DATAWIDTH)) ram (
		.clock(clock),
		.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
		.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
	);
end else begin : g_init
	wire [ADDRWIDTH-1:0] wr_addr = (INIT_WR == "B") ? address_b : address_a;
	wire [ADDRWIDTH-1:0] rd_addr = (INIT_WR == "B") ? address_a : address_b;
	wire [DATAWIDTH-1:0] wr_data = (INIT_WR == "B") ? data_b : data_a;
	wire                 wr_en   = (INIT_WR == "B") ? wren_b : wren_a;
	wire [ADDRWIDTH:0]   wr_top  = {1'b0, wr_addr};
	wire [DATAWIDTH-1:0] rd_data;

	assign q_a = (INIT_WR == "B") ? rd_data : {DATAWIDTH{1'b0}};
	assign q_b = (INIT_WR == "B") ? {DATAWIDTH{1'b0}} : rd_data;

	// numwords is the file's depth, so that a depth between two powers of two takes no more blocks than it needs
	altera_syncram #(
		.operation_mode                    ("DUAL_PORT"),
		.width_a                           (DATAWIDTH),
		.widthad_a                         (ADDRWIDTH),
		.numwords_a                        (NUMWORDS),
		.width_b                           (DATAWIDTH),
		.widthad_b                         (ADDRWIDTH),
		.numwords_b                        (NUMWORDS),
		.address_reg_b                     ("CLOCK1"),
		.outdata_reg_b                     ("UNREGISTERED"),
		.outdata_aclr_b                    ("NONE"),
		.clock_enable_input_a              ("BYPASS"),
		.clock_enable_input_b              ("BYPASS"),
		.clock_enable_output_b             ("BYPASS"),
		.read_during_write_mode_mixed_ports("DONT_CARE"),
		.power_up_uninitialized            ("FALSE"),
		.init_file                         (MEM_INIT_FILE),
		.ram_block_type                    ("M20K"),
		.intended_device_family            ("Agilex 5"),
		.lpm_type                          ("altera_syncram")
	) ram (
		.clock0    (clock),
		.clock1    (clock),
		.address_a (wr_addr),
		.data_a    (wr_data),
		.wren_a    (wr_en && (wr_top < NUMWORDS)),
		.address_b (rd_addr),
		.q_b       (rd_data)
	);
end
endgenerate

endmodule

`default_nettype wire
