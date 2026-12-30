// SPDX-License-Identifier: GPL-3.0-or-later
// One write port and one registered read port: the block RAM shape of the DE25 build. A read of the word being written gives the old one.
`default_nettype none
module xybots_sdp #(parameter integer AW = 9, DW = 8)
(
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [DW-1:0] wd,
	input  wire [AW-1:0] ra,
	output reg  [DW-1:0] q
);
(* ramstyle = "M20K" *) reg [DW-1:0] mem [0:(1<<AW)-1];
integer i;
initial for (i = 0; i < (1<<AW); i = i + 1) mem[i] = {DW{1'b0}};
always @(posedge clk) begin
	if (we) mem[wa] <= wd;
	q <= mem[ra];
end
endmodule
`default_nettype wire
