// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  ep_ram_a5.sv -- the Enterprise's block RAMs on Agilex 5 (de25/README.md)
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

// The modules of rtl/rom.v and rtl/dprs.v, and wd177x_dpram of rtl/wd17xx.v, with their names and ports, on the framework's
// RAMs (de25/rtl/ram_a5.sv). Every read has upstream's one clock.

// the system ROM, copied to the SDRAM at the start. An empty one gives a black machine and no error: read the RAM report
module rom #(parameter KB = 0, parameter FN = "")
(
	input  wire                      clock,
	input  wire[$clog2(KB*1024)-1:0] a,
	output wire[                7:0] q
);

a5_spram_sz #(.addr_width($clog2(KB*1024)), .data_width(8), .mem_init_file("rom/exos_exdos_isdos_file_sdext.mif")) ram
(
	.clock  (clock),
	.address(a),
	.data   (8'h00),
	.enable (1'b1),
	.wren   (1'b0),
	.q      (q),
	.cs     (1'b1)
);

endmodule

// Nick's copy of the video RAM: the CPU's clock writes, the video clock reads. A read that meets a write is undefined, as on the DE10
module dprs #(parameter KB = 0)
(
	input  wire                      clock1,
	input  wire[$clog2(KB*1024)-1:0] a1,
	output wire[                7:0] q1,
	input  wire                      clock2,
	input  wire[$clog2(KB*1024)-1:0] a2,
	input  wire[                7:0] d2,
	input  wire                      w2
);

localparam AW = $clog2(KB*1024);

a5_dpram_difclk #(.addr_width_a(AW), .data_width_a(8), .addr_width_b(AW), .data_width_b(8)) ram
(
	.clock0   (clock2), .address_a(a2), .data_a(d2),    .enable_a(1'b1), .wren_a(w2),   .q_a(),   .cs_a(1'b1),
	.clock1   (clock1), .address_b(a1), .data_b(8'h00), .enable_b(1'b1), .wren_b(1'b0), .q_b(q1), .cs_b(1'b1)
);

endmodule

// the floppy's sector buffer: both ports read and write on one clock, each sees the new data of its own write
module wd177x_dpram #(parameter DATAWIDTH = 8, parameter ADDRWIDTH = 12)
(
	input  wire                clock,
	input  wire[ADDRWIDTH-1:0] address_a,
	input  wire[DATAWIDTH-1:0] data_a,
	input  wire                wren_a,
	output wire[DATAWIDTH-1:0] q_a,
	input  wire[ADDRWIDTH-1:0] address_b,
	input  wire[DATAWIDTH-1:0] data_b,
	input  wire                wren_b,
	output wire[DATAWIDTH-1:0] q_b
);

a5_tdp #(.ABITS(ADDRWIDTH), .BYTES(1), .BSIZE(DATAWIDTH)) ram
(
	.clock    (clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);

endmodule

`default_nettype wire
