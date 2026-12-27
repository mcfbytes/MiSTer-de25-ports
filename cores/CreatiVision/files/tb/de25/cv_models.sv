// SPDX-License-Identifier: GPL-3.0-or-later
// For tb/de25/cv_elab.sh: Altera's RAM as ram_a5.sv's one-port form uses it, and a Verilog side of ram_a5.vhd's spram,
// whose generics a netlist of GHDL's would have fixed.
module altera_syncram #(parameter operation_mode = "", width_a = 8, widthad_a = 8, numwords_a = 256, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", ram_block_type = "", intended_device_family = "", lpm_type = "", init_file = "")
(
	input  wire                 clock0,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	input  wire                 wren_a,
	output reg  [width_a-1:0]   q_a
);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin
	if (wren_a) mem[address_a] <= data_a;
	q_a <= wren_a ? {width_a{1'bx}} : mem[address_a];   // DONT_CARE while it writes
end
endmodule

module spram #(parameter addr_width = 8, data_width = 8, mem_init_file = " ", mem_name = "MEM")
(
	input  wire                  clock,
	input  wire [addr_width-1:0] address,
	input  wire [data_width-1:0] data,
	input  wire                  enable, wren, cs,
	output wire [data_width-1:0] q
);
a5_spram_sz #(.addr_width(addr_width), .data_width(data_width), .numwords(2**addr_width), .mem_init_file(mem_init_file),
	.mem_name(mem_name)) ram(.clock(clock), .address(address), .data(data), .enable(enable), .wren(wren), .q(q), .cs(cs));
endmodule
