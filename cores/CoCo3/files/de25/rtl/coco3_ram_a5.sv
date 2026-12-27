// SPDX-License-Identifier: GPL-3.0-or-later
// The CoCo3 core's RAMs on the DE25-Nano, around the framework's a5_* blocks (de25/NOTES.md, "Block RAM"). Upstream's
// module names, except coco_vdac_a5, whose read side has a clock enable.
`default_nettype none

// rtl/sram/coco_ram.vhd, the cassette image: written on CLK, read without a clock there. ADDR changes on CLK's rising
// edge and every reader is on it too, so a read on the falling edge gives each of them the same byte.
module COCO_SRAM
(
	input  wire        CLK,
	input  wire [15:0] ADDR,
	input  wire        R_W,      // 0 writes
	input  wire  [7:0] DATA_I,
	output wire  [7:0] DATA_O
);
a5_dpram_difclk #(.addr_width_a(16), .data_width_a(8), .addr_width_b(16), .data_width_b(8)) ram
(
	.clock0(CLK), .address_a(ADDR), .data_a(DATA_I), .enable_a(1'b1), .wren_a(~R_W), .q_a(), .cs_a(1'b1),
	.clock1(~CLK), .address_b(ADDR), .data_b(8'd0), .enable_b(1'b1), .wren_b(1'b0), .q_b(DATA_O), .cs_b(1'b1)
);
endmodule

// rtl/sram/coco_vid_ram_buf.vhd, the line buffer: written on CLK (114.5 MHz), read without a clock there. ADDR_O
// changes on clk_sys's falling edge and its readers are on that edge; CLK_R is clk_sys, read on the rising one.
module COCO_VID_RAM_BUF
(
	input  wire        CLK,
	input  wire        CLK_R,
	input  wire  [8:0] ADDR_I,
	input  wire  [8:0] ADDR_O,
	input  wire        WE,
	input  wire [15:0] DATA_I,
	output wire [15:0] DATA_O
);
a5_dpram_difclk #(.addr_width_a(9), .data_width_a(16), .addr_width_b(9), .data_width_b(16)) ram
(
	.clock0(CLK), .address_a(ADDR_I), .data_a(DATA_I), .enable_a(1'b1), .wren_a(WE), .q_a(), .cs_a(1'b1),
	.clock1(CLK_R), .address_b(ADDR_O), .data_b(16'd0), .enable_b(1'b1), .wren_b(1'b0), .q_b(DATA_O), .cs_b(1'b1)
);
endmodule

// rtl/VDAC.v, the 256-colour table: address and output registers on the pixel clock there, here on clk with ce, the
// rising edge the pixel clock rises on. The RAM's own address register runs between the two.
module coco_vdac_a5
(
	input  wire        clk,
	input  wire        ce,
	input  wire  [7:0] rdaddress,
	output reg  [15:0] q,
	input  wire [15:0] data,
	input  wire  [7:0] wraddress,
	input  wire        wren
);
reg   [7:0] addr_r;
wire [15:0] ram_q;
always @(posedge clk) if (ce) begin
	addr_r <= rdaddress;
	q      <= ram_q;
end
a5_dpram_difclk #(.addr_width_a(8), .data_width_a(16), .addr_width_b(8), .data_width_b(16), .mem_init_file("rtl/VDAC.mif")) ram
(
	.clock0(clk), .address_a(wraddress), .data_a(data), .enable_a(1'b1), .wren_a(wren), .q_a(), .cs_a(1'b1),
	.clock1(clk), .address_b(addr_r), .data_b(16'd0), .enable_b(1'b1), .wren_b(1'b0), .q_b(ram_q), .cs_b(1'b1)
);
endmodule

// The sector buffers of sdc.sv and Cassette_Write.sv: as there, a port that writes reads its own new byte
module sdc_dpram
(
	input  wire       clock,
	input  wire [8:0] address_a,
	input  wire [7:0] data_a,
	input  wire       wren_a,
	output wire [7:0] q_a,
	input  wire [8:0] address_b,
	input  wire [7:0] data_b,
	input  wire       wren_b,
	output wire [7:0] q_b
);
a5_tdp #(.ABITS(9), .BYTES(1), .BSIZE(8)) ram
(
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);
endmodule

module cass_dpram
(
	input  wire       clock,
	input  wire [8:0] address_a,
	input  wire [7:0] data_a,
	input  wire       wren_a,
	output wire [7:0] q_a,
	input  wire [8:0] address_b,
	input  wire [7:0] data_b,
	input  wire       wren_b,
	output wire [7:0] q_b
);
a5_tdp #(.ABITS(9), .BYTES(1), .BSIZE(8)) ram
(
	.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);
endmodule

`default_nettype wire
