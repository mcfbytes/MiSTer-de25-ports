// SPDX-License-Identifier: GPL-3.0-or-later
// The core's memories on the DE25-Nano, in place of rtl/rom.v, spram.sv, dpramv.sv and bram.sv: the same module names,
// parameters and ports, on the M20K forms of de25/rtl/ram_a5.sv. Both clocks of a two-port RAM are clk_sys (de25/NOTES.md).

`default_nettype none

// A ROM. FN is a $readmemh file, from the project root: read its contents in the synthesis report.
module rom #(
	parameter AW = 14,
	parameter DW = 8,
	parameter FN = "rom8x16K.hex"
) (
	input  wire          clock,
	input  wire          enable,
	output reg  [DW-1:0] q,
	input  wire [AW-1:0] address
);

(* ramstyle = "M20K" *) reg [DW-1:0] d [0:(1<<AW)-1];
initial $readmemh(FN, d);
always @(posedge clock) if (enable) q <= d[address];

endmodule


// One port. Upstream's gives the written data on the clock after a write; Agilex 5 leaves it undefined, so a copy of that
// data goes out instead. Upstream reads neither `cs` nor `enable`; the core ties both to 1.
module spramv #(
	parameter widthad_a = 10,
	parameter width_a   = 8,
	parameter init_file = ""
) (
	input  wire                 clock,
	input  wire                 wren,
	input  wire [widthad_a-1:0] address,
	input  wire [width_a-1:0]   data,
	output wire [width_a-1:0]   q,
	input  wire                 cs,
	input  wire                 enable
);

reg                wr_q = 1'b0;
reg  [width_a-1:0] data_q;
wire [width_a-1:0] ram_q;
always @(posedge clock) begin
	wr_q   <= wren;
	data_q <= data;
end
assign q = wr_q ? data_q : ram_q;

a5_spram_sz #(.addr_width(widthad_a), .data_width(width_a), .numwords(2**widthad_a)) ram (
	.clock(clock), .address(address), .data(data), .enable(1'b1), .wren(wren), .q(ram_q), .cs(1'b1)
);

endmodule


// Two ports that both read and write, one clock, no contents. Each port gives the new data of its own write, as upstream's.
// A byte that one port reads while the other writes it is undefined here (de25/NOTES.md, "Block RAM": nobody uses one).
module dpramv #(
	parameter width_a   = 8,
	parameter widthad_a = 10,
	parameter init_file = "",
	parameter prefix    = "",
	parameter p         = ""
) (
	input  wire                 clock_a,
	input  wire                 wren_a,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	output wire [width_a-1:0]   q_a,
	input  wire                 clock_b,
	input  wire                 wren_b,
	input  wire [widthad_a-1:0] address_b,
	input  wire [width_a-1:0]   data_b,
	output wire [width_a-1:0]   q_b,
	input  wire                 byteena_a,
	input  wire                 byteena_b,
	input  wire                 ce_a,
	input  wire                 enable_b
);

a5_tdp #(.ABITS(widthad_a), .BYTES(1), .BSIZE(width_a)) ram (
	.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);

endmodule


// The sector buffers: the same RAM under upstream's other name
module bram #(
	parameter width_a   = 8,
	parameter widthad_a = 10,
	parameter init_file = ""
) (
	input  wire                 clock_a,
	input  wire                 wren_a,
	input  wire [widthad_a-1:0] address_a,
	input  wire [width_a-1:0]   data_a,
	output wire [width_a-1:0]   q_a,
	input  wire                 clock_b,
	input  wire                 wren_b,
	input  wire [widthad_a-1:0] address_b,
	input  wire [width_a-1:0]   data_b,
	output wire [width_a-1:0]   q_b,
	input  wire                 byteena_a,
	input  wire                 byteena_b,
	input  wire                 enable_a,
	input  wire                 enable_b
);

a5_tdp #(.ABITS(widthad_a), .BYTES(1), .BSIZE(width_a)) ram (
	.clock(clock_a),
	.address_a(address_a), .data_a(data_a), .wren_a(wren_a), .byteena_a(1'b1), .q_a(q_a),
	.address_b(address_b), .data_b(data_b), .wren_b(wren_b), .byteena_b(1'b1), .q_b(q_b)
);

endmodule

`default_nettype wire
