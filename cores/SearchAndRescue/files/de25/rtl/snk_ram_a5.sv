// SPDX-License-Identifier: GPL-3.0-or-later
// The block RAMs of rtl/mem/dual_port_ram.vhd (an altsyncram with two ports on two clocks) in the shapes an M20K has: one clock, one write
// port and one read port in each copy. An enable stands for the DE10's made clocks. Contents are 0 at power-up, as there.
`default_nettype none

// one write port, one read port. A read of the word written on the same edge gives the old one.
module snk_sdp #(parameter integer LEN = 512, DW = 8, parameter integer AW = $clog2(LEN))
(
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [DW-1:0] wd,
	input  wire          re,
	input  wire [AW-1:0] ra,
	output reg  [DW-1:0] q = 0
);
(* ramstyle = "M20K" *) reg [DW-1:0] mem [0:LEN-1];
integer i;
initial for (i = 0; i < LEN; i = i + 1) mem[i] = 0;
always @(posedge clk) begin
	if (re) q <= mem[ra];
	if (we) mem[wa] <= wd;
end
endmodule

// port A writes and reads at its enable, a write giving the new word on q_a; port B reads on every clock.
// Each port reads a copy of its own; synthesis drops the copy nobody reads.
module snk_cpuram #(parameter integer LEN = 512, DW = 8, parameter integer AW = $clog2(LEN))
(
	input  wire          clk,
	input  wire          ce_a,
	input  wire [AW-1:0] address_a,
	input  wire          wren_a,
	input  wire [DW-1:0] data_a,
	output wire [DW-1:0] q_a,
	input  wire [AW-1:0] address_b,
	output wire [DW-1:0] q_b
);
wire          we = ce_a & wren_a;
wire [DW-1:0] old;
reg           wrote = 0;
reg  [DW-1:0] word  = 0;
always @(posedge clk) if (ce_a) begin wrote <= wren_a; word <= data_a; end
assign q_a = wrote ? word : old;
snk_sdp #(.LEN(LEN), .DW(DW)) cpu   (.clk(clk), .we(we), .wa(address_a), .wd(data_a), .re(ce_a), .ra(address_a), .q(old));
snk_sdp #(.LEN(LEN), .DW(DW)) video (.clk(clk), .we(we), .wa(address_a), .wd(data_a), .re(1'b1), .ra(address_b), .q(q_b));
endmodule

// Two ports that both read and write (port A at its enable) and never write in the same clock: the CPU, and the score or MCU logic. A write
// gives the new word on its own port and the old one on the other, as rtl/mem/dual_port_ram.vhd does. One copy for each reader.
module snk_dualram #(parameter integer LEN = 512, DW = 8, parameter integer AW = $clog2(LEN))
(
	input  wire          clk,
	input  wire          ce_a,
	input  wire [AW-1:0] address_a,
	input  wire          wren_a,
	input  wire [DW-1:0] data_a,
	output wire [DW-1:0] q_a,
	input  wire [AW-1:0] address_b,
	input  wire          wren_b,
	input  wire [DW-1:0] data_b,
	output wire [DW-1:0] q_b
);
wire          wea = ce_a & wren_a;
wire          we = wea | wren_b;
wire [AW-1:0] wa = wea ? address_a : address_b;
wire [DW-1:0] wd = wea ? data_a : data_b;
wire [DW-1:0] old_a, old_b;
reg           wrote_a = 0, wrote_b = 0;
reg  [DW-1:0] word_a = 0, word_b = 0;
always @(posedge clk) begin
	if (ce_a) begin wrote_a <= wren_a; word_a <= data_a; end
	wrote_b <= wren_b; word_b <= data_b;
end
assign q_a = wrote_a ? word_a : old_a;
assign q_b = wrote_b ? word_b : old_b;
snk_sdp #(.LEN(LEN), .DW(DW)) side_a (.clk(clk), .we(we), .wa(wa), .wd(wd), .re(ce_a), .ra(address_a), .q(old_a));
snk_sdp #(.LEN(LEN), .DW(DW)) side_b (.clk(clk), .we(we), .wa(wa), .wd(wd), .re(1'b1), .ra(address_b), .q(old_b));
endmodule
`default_nettype wire
