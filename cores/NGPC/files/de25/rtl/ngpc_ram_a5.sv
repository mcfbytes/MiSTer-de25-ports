// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  ngpc_ram_a5.sv -- the NGPC core's block RAMs on the DE25-Nano (Agilex 5)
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

// rtl/Mem/cache_ram.v's and cache_ram_be.sv's modules, same names, parameters and ports, inferred as M20K (their
// altsyncram has no Agilex 5 model). One clock; read data one clock after the address; a port reads its own new data.
// The two init-file parameters are kept so an instance may name them: no instance sets one, and nothing reads them here.

// Two ports of one width. A port whose write enable is tied to 0 leaves a simple dual-port RAM. What one port reads
// of the word the other writes in that clock is open here, as in the original (altsyncram's default).
module ngpc_a5_tdp
#(
	parameter AW = 7,
	parameter DW = 8
)
(
	input  wire          clk,
	input  wire [AW-1:0] addr_a,
	input  wire          we_a,
	input  wire [DW-1:0] d_a,
	output reg  [DW-1:0] q_a,
	input  wire [AW-1:0] addr_b,
	input  wire          we_b,
	input  wire [DW-1:0] d_b,
	output reg  [DW-1:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:(1<<AW)-1];
integer i;

// zero at configuration (power_up_uninitialized FALSE); the output registers start at 0 too
initial begin
	for (i = 0; i < (1<<AW); i = i + 1) mem[i] = {DW{1'b0}};
	q_a = {DW{1'b0}};
	q_b = {DW{1'b0}};
end

always @(posedge clk) begin
	if (we_a) begin
		mem[addr_a] <= d_a;
		q_a <= d_a;
	end
	else q_a <= mem[addr_a];
end

always @(posedge clk) begin
	if (we_b) begin
		mem[addr_b] <= d_b;
		q_b <= d_b;
	end
	else q_b <= mem[addr_b];
end

endmodule


module cache_ram_dp
#(
	parameter ADDR_WIDTH = 7,
	parameter DATA_WIDTH = 32,
	parameter MEM_INIT_FILE = " ",
	parameter DEVICE_FAMILY = "Agilex 5",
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

ngpc_a5_tdp #(.AW(ADDR_WIDTH), .DW(DATA_WIDTH)) u_ram
(
	.clk(clk_i),
	.addr_a(addr_a_i), .we_a(wren_a_i), .d_a(wdata_a_i), .q_a(q_a_o),
	.addr_b(addr_b_i), .we_b(wren_b_i), .d_b(wdata_b_i), .q_b(q_b_o)
);

endmodule


// One RAM per byte lane: Quartus Prime Pro builds a byte-enabled true dual-port RAM in one array as registers
// (Info 276007). A masked lane reads the old byte; the original leaves it undefined and no design may rely on it.
module cache_ram_dp_be
#(
	parameter ADDR_WIDTH = 10,
	parameter DATA_WIDTH = 16,
	parameter MEM_INIT_FILE = " ",
	parameter DEVICE_FAMILY = "Agilex 5",
	parameter SIM_INIT_FILE = " "
)
(
	input  wire                      clk_i,
	input  wire [ADDR_WIDTH-1:0]     addr_a_i,
	input  wire                      wren_a_i,
	input  wire [(DATA_WIDTH/8)-1:0] be_a_i,
	input  wire [DATA_WIDTH-1:0]     wdata_a_i,
	output wire [DATA_WIDTH-1:0]     q_a_o,
	input  wire [ADDR_WIDTH-1:0]     addr_b_i,
	input  wire                      wren_b_i,
	input  wire [(DATA_WIDTH/8)-1:0] be_b_i,
	input  wire [DATA_WIDTH-1:0]     wdata_b_i,
	output wire [DATA_WIDTH-1:0]     q_b_o
);

genvar b;
generate
	for (b = 0; b < DATA_WIDTH/8; b = b + 1) begin : lane
		ngpc_a5_tdp #(.AW(ADDR_WIDTH), .DW(8)) u_ram
		(
			.clk(clk_i),
			.addr_a(addr_a_i), .we_a(wren_a_i & be_a_i[b]), .d_a(wdata_a_i[b*8 +: 8]), .q_a(q_a_o[b*8 +: 8]),
			.addr_b(addr_b_i), .we_b(wren_b_i & be_b_i[b]), .d_b(wdata_b_i[b*8 +: 8]), .q_b(q_b_o[b*8 +: 8])
		);
	end
endgenerate

endmodule

`default_nettype wire
