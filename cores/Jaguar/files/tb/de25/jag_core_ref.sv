// SPDX-License-Identifier: GPL-3.0-or-later
// Block RAMs for upstream's text in jag_core.sh, as the DE10's are (jag_ram.sh holds the DE25 forms against Quartus's own
// altsyncram model): a port reads its own new data, the other port's write of that clock reads as old data.
module altsyncram #(parameter width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 8, widthad_b = 8, numwords_b = 256,
	operation_mode = "", outdata_reg_a = "", outdata_reg_b = "", address_reg_b = "", clock_enable_input_a = "", clock_enable_input_b = "",
	clock_enable_output_a = "", clock_enable_output_b = "", indata_reg_b = "", intended_device_family = "", lpm_type = "", lpm_hint = "",
	outdata_aclr_a = "", outdata_aclr_b = "", power_up_uninitialized = "", read_during_write_mode_mixed_ports = "",
	read_during_write_mode_port_a = "", read_during_write_mode_port_b = "", width_byteena_a = 1, width_byteena_b = 1,
	wrcontrol_wraddress_reg_b = "", init_file = "") (
	input wire clock0, clock1, wren_a, wren_b, input wire [widthad_a-1:0] address_a, input wire [widthad_b-1:0] address_b,
	input wire [width_a-1:0] data_a, input wire [width_b-1:0] data_b, output wire [width_a-1:0] q_a, output wire [width_b-1:0] q_b,
	input wire aclr0, aclr1, addressstall_a, addressstall_b, byteena_a, byteena_b, clocken0, clocken1, clocken2, clocken3, rden_a, rden_b,
	output wire [2:0] eccstatus);
reg [width_a-1:0] m [0:(1<<widthad_a)-1];
reg [width_a-1:0] a0 = 0, a1 = 0;
reg [width_b-1:0] b0 = 0, b1 = 0;
integer i;
initial for (i = 0; i < (1 << widthad_a); i = i + 1) m[i] = 0;
always @(posedge clock0) begin
	a0 <= wren_a ? data_a : m[address_a]; a1 <= a0;
	if (wren_a) m[address_a] <= data_a;
	if (operation_mode == "BIDIR_DUAL_PORT") begin
		b0 <= wren_b ? data_b : width_b'(m[widthad_a'(address_b)]); b1 <= b0;
		if (wren_b) m[widthad_a'(address_b)] <= width_a'(data_b);
	end
end
assign q_a = outdata_reg_a == "CLOCK0" ? a1 : a0;
assign q_b = outdata_reg_b == "CLOCK0" ? b1 : b0;
endmodule

module spram_sz #(parameter ADDR_WIDTH = 8, DATA_WIDTH = 8, addr_width = ADDR_WIDTH, data_width = DATA_WIDTH, numwords = 1 << addr_width,
	mem_init_file = " ", MEM_NAME = "", mem_name = "") (
	input wire clock, input wire [addr_width-1:0] address, input wire [data_width-1:0] data, input wire wren, enable, cs,
	output reg [data_width-1:0] q);
reg [data_width-1:0] m [0:(1<<addr_width)-1];
integer i;
initial begin
	for (i = 0; i < (1 << addr_width); i = i + 1) m[i] = 0;
	if (mem_init_file == "rtl/gdbios/gdbios.mif") $readmemh("rtl/gdbios/gdbios.hex", m);
	if (mem_init_file == "rtl/gdbios/gdext.mif") $readmemh("rtl/gdbios/gdext.hex", m);
end
always @(posedge clock) begin
	q <= wren ? data : m[address];
	if (wren) m[address] <= data;
end
endmodule

module spram #(parameter ADDR_WIDTH = 8, DATA_WIDTH = 8, addr_width = ADDR_WIDTH, data_width = DATA_WIDTH, mem_init_file = " ",
	MEM_NAME = "", mem_name = "") (
	input wire clock, input wire [addr_width-1:0] address, input wire [data_width-1:0] data, input wire wren, enable, cs,
	output wire [data_width-1:0] q);
spram_sz #(.addr_width(addr_width), .data_width(data_width), .mem_init_file(mem_init_file)) r(.clock(clock), .address(address), .data(data),
	.wren(wren), .q(q));
endmodule

module dpram #(parameter addr_width = 8, data_width = 8, mem_init_file = " ") (
	input wire clock, input wire [addr_width-1:0] address_a, address_b, input wire [data_width-1:0] data_a, data_b, input wire wren_a, wren_b,
	enable_a, enable_b, cs_a, cs_b, output reg [data_width-1:0] q_a, q_b);
reg [data_width-1:0] m [0:(1<<addr_width)-1];
integer i;
initial for (i = 0; i < (1 << addr_width); i = i + 1) m[i] = 0;
always @(posedge clock) begin
	q_a <= wren_a ? data_a : m[address_a]; if (wren_a) m[address_a] <= data_a;
	q_b <= wren_b ? data_b : m[address_b]; if (wren_b) m[address_b] <= data_b;
end
endmodule
