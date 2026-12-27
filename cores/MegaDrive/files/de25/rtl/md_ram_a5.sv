// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  md_ram_a5.sv -- the Mega Drive core's RAMs on the DE25-Nano, for rtl/bram.vhd and rtl/SVP/mlab.vhd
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

// The DE10's altsyncram answers, inferred: an M20K's read during a write is taken as undefined (no_rw_check) and the
// port's own new data is added in logic (de25/NOTES.md, "RAMs"). MD_A5_RDW_X makes the array's own answer X (md_ram.sh).
`ifdef MD_A5_RDW_X
`define MD_RAW(hit, w, v) ((hit) ? {w{1'bx}} : (v))
`else
`define MD_RAW(hit, w, v) (v)
`endif

// one port: read data one clock after the address, a write reads its own data (the SVP's program RAM)
module md_a5_sp #(parameter AW = 10, parameter DW = 16)
(
	input  wire          clk,
	input  wire [AW-1:0] addr,
	input  wire [DW-1:0] d,
	input  wire          we,
	output wire [DW-1:0] q
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] q_raw = 0, d_q = 0;
reg          we_q = 1'b0;
integer i;
initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;

always @(posedge clk) begin
	if (we) mem[addr] <= d;
	q_raw <= `MD_RAW(we, DW, mem[addr]);
	we_q  <= we;
	d_q   <= d;
end
assign q = we_q ? d_q : q_raw;

endmodule


// one port of 32 bytes with byte enables (the VRAM), named and not inferred so that four enables share an M20K. In the
// clock after a write q is undefined: rtl/nuked-md/vram.v forwards the byte written, where the DE10's RAM shows it.
module md_a5_vram
(
	input  wire         clk,
	input  wire   [7:0] addr,
	input  wire [255:0] d,
	input  wire  [31:0] be,
	input  wire         we,
	output wire [255:0] q
);

altera_syncram #(
	.operation_mode                ("SINGLE_PORT"),
	.width_a                       (256),
	.widthad_a                     (8),
	.numwords_a                    (256),
	.width_byteena_a               (32),
	.byte_size                     (8),
	.outdata_reg_a                 ("UNREGISTERED"),
	.outdata_aclr_a                ("NONE"),
	.clock_enable_input_a          ("BYPASS"),
	.clock_enable_output_a         ("BYPASS"),
	.read_during_write_mode_port_a ("DONT_CARE"),
	.power_up_uninitialized        ("FALSE"),
	.ram_block_type                ("M20K"),
	.intended_device_family        ("Agilex 5"),
	.lpm_type                      ("altera_syncram")
) ram (
	.clock0    (clk),
	.address_a (addr),
	.data_a    (d),
	.byteena_a (be),
	.wren_a    (we),
	.q_a       (q)
);

endmodule


// two ports on one clock, both read and write; a port reads its own new data, the other port's in that clock is undefined
module md_a5_tdp #(parameter AW = 13, parameter DW = 8)
(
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

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
reg [DW-1:0] qa_raw = 0, qb_raw = 0, fa = 0, fb = 0;
reg          sa = 1'b0, sb = 1'b0;
integer i;
initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;

always @(posedge clk) begin
	if (we_a) mem[addr_a] <= d_a;
	qa_raw <= `MD_RAW(we_a || (we_b && addr_b == addr_a), DW, mem[addr_a]);
	sa <= we_a;
	fa <= d_a;
end
always @(posedge clk) begin
	if (we_b) mem[addr_b] <= d_b;
	qb_raw <= `MD_RAW(we_b || (we_a && addr_a == addr_b), DW, mem[addr_b]);
	sb <= we_b;
	fb <= d_b;
end
assign q_a = sa ? fa : qa_raw;
assign q_b = sb ? fb : qb_raw;

endmodule


// md_a5_tdp in byte lanes: port A a byte wide (WIDE_A 0: address bit 0 selects the lane, 0 the low byte) or a word with
// byte enables (WIDE_A 1), port B a word
module md_a5_lanes #(parameter AW = 16, parameter WIDE_A = 0)   // AW: the word address
(
	input  wire               clk,
	input  wire [AW-WIDE_A:0] addr_a,
	input  wire        [15:0] d_a,        // a byte on both halves for WIDE_A 0
	input  wire         [1:0] be_a,       // WIDE_A 1
	input  wire               we_a,
	output wire        [15:0] q_a,        // WIDE_A 0: the byte on both halves
	input  wire      [AW-1:0] addr_b,
	input  wire        [15:0] d_b,
	input  wire               we_b,
	output wire        [15:0] q_b
);

wire [AW-1:0] wa = addr_a[AW-WIDE_A -: AW];
wire    [1:0] la = WIDE_A ? be_a : (addr_a[0] ? 2'b10 : 2'b01);
wire   [15:0] qa;
md_a5_tdp #(.AW(AW), .DW(8)) lo(.clk(clk), .addr_a(wa), .d_a(d_a[7:0]),  .we_a(we_a & la[0]), .q_a(qa[7:0]),
	.addr_b(addr_b), .d_b(d_b[7:0]),  .we_b(we_b), .q_b(q_b[7:0]));
md_a5_tdp #(.AW(AW), .DW(8)) hi(.clk(clk), .addr_a(wa), .d_a(d_a[15:8]), .we_a(we_a & la[1]), .q_a(qa[15:8]),
	.addr_b(addr_b), .d_b(d_b[15:8]), .we_b(we_b), .q_b(q_b[15:8]));

reg sel = 1'b0;
always @(posedge clk) sel <= addr_a[0];
assign q_a = WIDE_A ? qa : {2{sel ? qa[15:8] : qa[7:0]}};

endmodule


// written on one clock, read on another (the TMSS ROM, loaded on clk_sys)
module md_a5_sdp2 #(parameter AW = 10, parameter DW = 16)
(
	input  wire          wclk,
	input  wire [AW-1:0] waddr,
	input  wire [DW-1:0] d,
	input  wire          we,
	input  wire          rclk,
	input  wire [AW-1:0] raddr,
	output reg  [DW-1:0] q = 0
);

(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] rom [0:2**AW-1];
integer i;
initial for (i = 0; i < 2**AW; i = i + 1) rom[i] = 0;
always @(posedge wclk) if (we) rom[waddr] <= d;
always @(posedge rclk) q <= rom[raddr];

endmodule


// the Master System boot ROM: mboot.hex is rtl/mboot.mif's contents (md_ram.sh compares them)
module md_a5_mboot
(
	input  wire        clk,
	input  wire [13:0] addr,
	output reg   [7:0] q
);

(* ramstyle = "M20K" *) reg [7:0] mem [0:16383];
initial $readmemh("de25/rtl/mboot.hex", mem);
always @(posedge clk) q <= mem[addr];

endmodule


// written on the clock, read asynchronously (the SVP's two pointer RAMs)
module md_a5_mlab #(parameter AW = 8, parameter DW = 16)
(
	input  wire          clk,
	input  wire          we,
	input  wire [DW-1:0] d,
	input  wire [AW-1:0] wa,
	input  wire [AW-1:0] ra,
	output wire [DW-1:0] q
);

(* ramstyle = "MLAB, no_rw_check" *) reg [DW-1:0] mem [0:2**AW-1];
integer i;
initial for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;
always @(posedge clk) if (we) mem[wa] <= d;
assign q = mem[ra];

endmodule

`undef MD_RAW
`default_nettype wire
