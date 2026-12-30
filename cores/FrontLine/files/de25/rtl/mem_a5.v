// SPDX-License-Identifier: GPL-3.0-or-later
// The core's memories for Agilex 5, in place of rtl/dpram_dc.vhd (altsyncram with two ports on two clocks, which this family has not).

// A RAM that the CPU writes on clk_c and the picture reads on clk_v; the CPU's own reads come from a second copy.
module vram_a5 #(parameter AW = 8, parameter DW = 8, parameter CPU_READS = 1) (
	input  wire          clk_v,
	input  wire [AW-1:0] addr_v,
	output reg  [DW-1:0] q_v,
	input  wire          clk_c,
	input  wire [AW-1:0] addr_c,
	input  wire [DW-1:0] d_c,
	input  wire          we_c,
	output wire [DW-1:0] q_c
);
(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] vmem [0:(1<<AW)-1];
always @(posedge clk_c) if (we_c) vmem[addr_c] <= d_c;
always @(posedge clk_v) q_v <= vmem[addr_v];
generate
if (CPU_READS != 0) begin : copy
	ram_a5 #(.AW(AW), .DW(DW)) c(.clk(clk_c), .addr(addr_c), .d(d_c), .we(we_c), .q(q_c));
end else begin : none
	assign q_c = {DW{1'b0}};
end
endgenerate
endmodule

// one port; a write gives the new data at the output, as NEW_DATA does on the DE10
module ram_a5 #(parameter AW = 8, parameter DW = 8) (
	input  wire          clk,
	input  wire [AW-1:0] addr,
	input  wire [DW-1:0] d,
	input  wire          we,
	output reg  [DW-1:0] q
);
(* ramstyle = "M20K" *) reg [DW-1:0] smem [0:(1<<AW)-1];
always @(posedge clk)
	if (we) begin
		smem[addr] <= d;
		q <= d;
	end else q <= smem[addr];
endmodule

// two ports that both write, on one clock: the framework's form
module wram_a5 #(parameter AW = 11) (
	input  wire          clk,
	input  wire [AW-1:0] addr_a, addr_b,
	input  wire [7:0]    d_a, d_b,
	input  wire          we_a, we_b,
	output wire [7:0]    q_a, q_b
);
a5_tdp #(.ABITS(AW), .BYTES(1), .BSIZE(8)) ram(
	.clock(clk), .byteena_a(1'b1), .byteena_b(1'b1),
	.address_a(addr_a), .data_a(d_a), .wren_a(we_a), .q_a(q_a),
	.address_b(addr_b), .data_b(d_b), .wren_b(we_b), .q_b(q_b)
);
endmodule

// a ROM that the download fills; both clocks are the 48 MHz one
module rom_a5 #(parameter widthad_a = 8) (
	input  wire                 clock_a,
	input  wire [widthad_a-1:0] address_a,
	output reg  [7:0]           q_a,
	input  wire                 clock_b,
	input  wire [widthad_a-1:0] address_b,
	input  wire [7:0]           data_b,
	input  wire                 wren_b
);
(* ramstyle = "M20K, no_rw_check" *) reg [7:0] rmem [0:(1<<widthad_a)-1];
always @(posedge clock_b) if (wren_b) rmem[address_b] <= data_b;
always @(posedge clock_a) q_a <= rmem[address_a];
endmodule
