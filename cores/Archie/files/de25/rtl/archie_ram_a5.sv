// SPDX-License-Identifier: GPL-3.0-or-later
// The Archimedes core's RAMs on Agilex 5, all inferred M20K: rtl/bram.vhd's `dpram` (de25/rtl/ram_a5.vhd's has other
// ports), the CMOS RAM in place of `dpram_dif`, and rtl/amber's two cache RAMs. The floppy buffer is fdc1772_dpram_a5.sv.

`default_nettype none

// rtl/ide.v's sector buffers: two ports, one clock, each port reads what it writes. ide.v leaves the original's other
// ports open, so they are not here.
module dpram #(
	parameter addr_width = 8,
	parameter data_width = 8
)
(
	input  wire                  clock,

	input  wire [addr_width-1:0] address_a,
	input  wire [data_width-1:0] data_a,
	input  wire                  wren_a,
	output wire [data_width-1:0] q_a,

	input  wire [addr_width-1:0] address_b,
	input  wire [data_width-1:0] data_b,
	input  wire                  wren_b,
	output wire [data_width-1:0] q_b
);

a5_tdp #(.ABITS(addr_width), .BYTES(1), .BSIZE(data_width)) ram (.clock(clock),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b));

endmodule

// One byte lane of the CMOS RAM: a5_tdp with contents.
module archie_cmos_lane #(parameter INIT = "")
(
	input  wire       clock,
	input  wire [6:0] address_a,
	input  wire [7:0] data_a,
	input  wire       wren_a,
	output reg  [7:0] q_a,
	input  wire [6:0] address_b,
	input  wire [7:0] data_b,
	input  wire       wren_b,
	output reg  [7:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [7:0] mem [0:127];
initial $readmemh(INIT, mem);

always @(posedge clock) begin
	if (wren_a) begin
		mem[address_a] <= data_a;
		q_a <= data_a;
	end
	else q_a <= mem[address_a];
end

always @(posedge clock) begin
	if (wren_b) begin
		mem[address_b] <= data_b;
		q_b <= data_b;
	end
	else q_b <= mem[address_b];
end

endmodule

// dpram_dif #(8,8,7,16,"rtl/cmos.mif"): 256 bytes for the clock chip, 128 words for Main. Quartus Prime Pro infers no
// two-port RAM of two widths, so a lane holds the even bytes and one the odd; tb/de25/archie_src.py checks both files.
module archie_cmos_a5
(
	input  wire        clock,

	input  wire  [7:0] address_a,
	input  wire  [7:0] data_a,
	input  wire        wren_a,
	output wire  [7:0] q_a,

	input  wire  [6:0] address_b,
	input  wire [15:0] data_b,
	input  wire        wren_b,
	output wire [15:0] q_b
);

wire [7:0] even, odd;
reg        lane = 1'b0;
always @(posedge clock) lane <= address_a[0];
assign q_a = lane ? odd : even;

archie_cmos_lane #(.INIT("de25/rtl/cmos_even.hex")) r_even (.clock(clock),
	.address_a(address_a[7:1]), .data_a(data_a), .wren_a(wren_a & ~address_a[0]), .q_a(even),
	.address_b(address_b), .data_b(data_b[7:0]), .wren_b(wren_b), .q_b(q_b[7:0]));
archie_cmos_lane #(.INIT("de25/rtl/cmos_odd.hex")) r_odd (.clock(clock),
	.address_a(address_a[7:1]), .data_a(data_a), .wren_a(wren_a & address_a[0]), .q_a(odd),
	.address_b(address_b), .data_b(data_b[15:8]), .wren_b(wren_b), .q_b(q_b[15:8]));

endmodule

// rtl/amber/sram_line_en.v: one port, registered output (two clocks from address to data), new data on a write.
module sram_line_en #(
	parameter DATA_WIDTH         = 128,
	parameter ADDRESS_WIDTH      = 7,
	parameter INITIALIZE_TO_ZERO = 0    // the device clears every RAM at configuration
)
(
	input  wire                     i_clk,
	input  wire [ADDRESS_WIDTH-1:0] i_address,
	input  wire [DATA_WIDTH-1:0]    i_write_data,
	input  wire                     i_write_enable,
	output reg  [DATA_WIDTH-1:0]    o_read_data
);

(* ramstyle = "M20K" *) reg [DATA_WIDTH-1:0] line [0:(1<<ADDRESS_WIDTH)-1];
reg [DATA_WIDTH-1:0] q;

always @(posedge i_clk) begin
	if (i_write_enable) begin
		line[i_address] <= i_write_data;
		q <= i_write_data;
	end
	else q <= line[i_address];
	o_read_data <= q;
end

endmodule

// rtl/amber/sram_byte_en.v: the same, a byte lane for each enable.
module sram_byte_en #(
	parameter DATA_WIDTH    = 128,
	parameter ADDRESS_WIDTH = 7
)
(
	input  wire                     i_clk,
	input  wire [DATA_WIDTH-1:0]    i_write_data,
	input  wire                     i_write_enable,
	input  wire [ADDRESS_WIDTH-1:0] i_address,
	input  wire [DATA_WIDTH/8-1:0]  i_byte_enable,
	output wire [DATA_WIDTH-1:0]    o_read_data
);

genvar b;
generate
	for (b = 0; b < DATA_WIDTH/8; b = b + 1) begin : lane
		sram_line_en #(.DATA_WIDTH(8), .ADDRESS_WIDTH(ADDRESS_WIDTH)) ram (.i_clk(i_clk), .i_address(i_address),
			.i_write_data(i_write_data[b*8 +: 8]), .i_write_enable(i_write_enable & i_byte_enable[b]),
			.o_read_data(o_read_data[b*8 +: 8]));
	end
endgenerate

endmodule

`default_nettype wire
