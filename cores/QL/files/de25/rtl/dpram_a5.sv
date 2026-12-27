// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  dpram_a5.sv -- rtl/dpram.v's module on the DE25-Nano: the OS ROM, the video RAM, the microdrive image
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

// Upstream's name, parameters and ports; the build lists this file in place of rtl/dpram.v. One RAM for each byte, so that
// no RAM has a byte enable inside. Read data one rdclock after the address. NUMWORDS keeps the microdrive at 86 M20K.
module dpram #(parameter ADDRWIDTH=0, NUMWORDS=1<<ADDRWIDTH)
(
	input  wire                 wrclock,
	input  wire [ADDRWIDTH-1:0] wraddress,
	input  wire                 wren,
	input  wire           [1:0] byteena_a,
	input  wire          [15:0] data,

	input  wire                 rdclock,
	input  wire [ADDRWIDTH-1:0] rdaddress,
	output wire          [15:0] q
);

genvar n;
generate
	for(n = 0; n < 2; n = n + 1) begin : lane
		altera_syncram #(
			.operation_mode                    ("DUAL_PORT"),
			.width_a                           (8),
			.widthad_a                         (ADDRWIDTH),
			.numwords_a                        (NUMWORDS),
			.width_b                           (8),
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
			.ram_block_type                    ("M20K"),
			.intended_device_family            ("Agilex 5"),
			.lpm_type                          ("altera_syncram")
		) ram (
			.clock0    (wrclock),
			.clock1    (rdclock),
			.address_a (wraddress),
			.data_a    (data[n*8 +: 8]),
			.wren_a    (wren & byteena_a[n]),
			.address_b (rdaddress),
			.q_b       (q[n*8 +: 8])
		);
	end
endgenerate

endmodule

`default_nettype wire
