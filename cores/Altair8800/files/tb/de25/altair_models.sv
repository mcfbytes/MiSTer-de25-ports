// SPDX-License-Identifier: GPL-3.0-or-later
// Bench stand-ins: the one altera_syncram shape sram_image_a5.sv uses (SINGLE_PORT, UNREGISTERED, a .mif), its contents
// from the .hex files altair_upstream.py writes; and upstream's sram_image (altsyncram, ROM, output register) as up_sram_image.
//   MIFDIR   macro: the directory of the .hex files, a string
`timescale 1ns/1ps
`ifndef MIFDIR
`define MIFDIR "."
`endif
module altera_syncram #(
	parameter operation_mode = "", outdata_reg_a = "", outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "",
	parameter read_during_write_mode_port_a = "", power_up_uninitialized = "", ram_block_type = "", intended_device_family = "",
	parameter lpm_type = "", init_file = "", outdata_reg_b = "", outdata_aclr_b = "", clock_enable_input_b = "",
	parameter clock_enable_output_b = "", address_reg_b = "", read_during_write_mode_mixed_ports = "",
	parameter integer width_a = 1, widthad_a = 1, numwords_a = 2, width_b = 1, widthad_b = 1, numwords_b = 2
) (
	input  wire clock0, input wire clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b
);
reg [width_a-1:0] mem [0:numwords_a-1];
assign q_b = '0;
initial begin
	if (operation_mode != "SINGLE_PORT" || outdata_reg_a != "UNREGISTERED") begin $display("FAIL model: shape %s", operation_mode); $finish; end
	case (init_file)
		"./de25/rtl/background_2px.mif":      $readmemh({`MIFDIR, "/background_2px.hex"}, mem);
		"./graphics/background_palette.mif":  $readmemh({`MIFDIR, "/background_palette.hex"}, mem);
		"./graphics/sprites.mif":             $readmemh({`MIFDIR, "/sprites.hex"}, mem);
		"./graphics/sprites_palette.mif":     $readmemh({`MIFDIR, "/sprites_palette.hex"}, mem);
		default: begin $display("FAIL model: init_file %s", init_file); $finish; end
	endcase
end
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= (address_a < numwords_a) ? mem[address_a] : {width_a{1'bx}};
end
endmodule

module up_sram_image #(parameter ADDR_WIDTH = 8, DATA_WIDTH = 8, DEPTH = 256, MEMFILE = "") (
	input wire [ADDR_WIDTH-1:0] address, input wire clock, output reg [DATA_WIDTH-1:0] q
);
reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];
reg [DATA_WIDTH-1:0] m;
initial case (MEMFILE)
	"./graphics/background.mif":          $readmemh({`MIFDIR, "/background.hex"}, mem);
	"./graphics/background_palette.mif":  $readmemh({`MIFDIR, "/background_palette.hex"}, mem);
	"./graphics/sprites.mif":             $readmemh({`MIFDIR, "/sprites.hex"}, mem);
	"./graphics/sprites_palette.mif":     $readmemh({`MIFDIR, "/sprites_palette.hex"}, mem);
	default: begin $display("FAIL model: MEMFILE %s", MEMFILE); $finish; end
endcase
always @(posedge clock) begin
	m <= (address < DEPTH) ? mem[address] : {DATA_WIDTH{1'b1}};     // outside the picture the DE10's word is undefined
	q <= m;
end
endmodule
