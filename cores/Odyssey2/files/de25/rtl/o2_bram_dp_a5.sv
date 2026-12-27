// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  o2_bram_dp_a5.sv -- rtl/common/o2_bram_dp.sv for the Agilex 5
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

// Same module, parameters and ports; an inferred M20K in place of the M10K altsyncram: one clock, reads after one
// clock, a port that writes reads its new data. Contents: SIM_INIT_FILE, the .mem twin of the .mif, else zero.
module o2_bram_dp
#(
	parameter ADDR_WIDTH    = 7,
	parameter DATA_WIDTH    = 32,
	parameter MEM_INIT_FILE = " ",         // the DE10's .mif: not read here
	parameter DEVICE_FAMILY = "Cyclone V", // not read here
	parameter SIM_INIT_FILE = " "
)
(
	input  wire                  clk_i,
	input  wire [ADDR_WIDTH-1:0] addr_a_i,
	input  wire                  wren_a_i,
	input  wire [DATA_WIDTH-1:0] wdata_a_i,
	output wire [DATA_WIDTH-1:0] q_a_o,
	input  wire [ADDR_WIDTH-1:0] addr_b_i,
	input  wire                  wren_b_i,
	input  wire [DATA_WIDTH-1:0] wdata_b_i,
	output wire [DATA_WIDTH-1:0] q_b_o
);

(* ramstyle = "M20K, no_rw_check" *) reg [DATA_WIDTH-1:0] mem_q [0:(1<<ADDR_WIDTH)-1];
reg [DATA_WIDTH-1:0] q_a_out, q_b_out;

generate
	if (SIM_INIT_FILE == " ") begin : g_zero
		integer i;
		initial for (i = 0; i < (1<<ADDR_WIDTH); i = i + 1) mem_q[i] = {DATA_WIDTH{1'b0}};
	end
	else begin : g_file
		initial $readmemh(SIM_INIT_FILE, mem_q);
	end
endgenerate

always @(posedge clk_i) begin
	if (wren_a_i) begin
		mem_q[addr_a_i] <= wdata_a_i;
		q_a_out <= wdata_a_i;
	end
	else q_a_out <= mem_q[addr_a_i];
end

always @(posedge clk_i) begin
	if (wren_b_i) begin
		mem_q[addr_b_i] <= wdata_b_i;
		q_b_out <= wdata_b_i;
	end
	else q_b_out <= mem_q[addr_b_i];
end

assign q_a_o = q_a_out;
assign q_b_o = q_b_out;

endmodule
