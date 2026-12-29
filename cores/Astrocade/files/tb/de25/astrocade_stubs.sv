// SPDX-License-Identifier: GPL-3.0-or-later
// Bench stand-ins for what this core's elaboration and simulation have no source for: the core's IOPLL (de25/core_mhz)
// and the single-port altera_syncram that de25/rtl/ram_a5.sv makes of it.
`timescale 1ns/1ps

module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = refclk & ~rst;
assign outclk_1 = refclk & ~rst;
assign locked   = ~rst;
endmodule

// The word read in a clock that writes is undefined, as on Agilex 5; AST_RDW_NEW: the new word, as on the DE10;
// AST_RDW_LATE=n: undefined for n clocks after the write too.
module altera_syncram #(
	parameter operation_mode = "SINGLE_PORT", width_a = 8, widthad_a = 8, numwords_a = 256,
	parameter outdata_reg_a = "UNREGISTERED", outdata_aclr_a = "NONE",
	parameter clock_enable_input_a = "BYPASS", clock_enable_output_a = "BYPASS",
	parameter read_during_write_mode_port_a = "DONT_CARE", power_up_uninitialized = "FALSE", init_file = "",
	parameter ram_block_type = "M20K", intended_device_family = "Agilex 5", lpm_type = "altera_syncram"
) (
	input  wire                 clock0,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	input  wire                 wren_a,
	output reg  [width_a-1:0]   q_a
);
reg [width_a-1:0] mem [0:numwords_a-1];
integer late = 0;
integer i;
initial for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
always @(posedge clock0) begin
`ifdef AST_RDW_LATE
	late <= wren_a ? `AST_RDW_LATE : late != 0 ? late - 1 : 0;
`endif
	if (wren_a) mem[address_a] <= data_a;
`ifdef AST_RDW_NEW
	q_a <= wren_a ? data_a : mem[address_a];
`elsif AST_RDW_LATE
	q_a <= (wren_a || late != 0) ? {width_a{1'bx}} : mem[address_a];
`else
	q_a <= wren_a ? {width_a{1'bx}} : mem[address_a];
`endif
end
endmodule
