// SPDX-License-Identifier: GPL-3.0-or-later
// One write port and one registered read port with an enable. CHECK 1: a read of the word written on the same edge gives the old one;
// CHECK 0: any value, as the user never looks (with STEEL_SDP_X, for simulation, the word turned over, so that one who looks is found).
`default_nettype none
module steel_sdp #(parameter integer AW=10,DW=8,CHECK=0,parameter [DW-1:0] FILL=0)
(
	input  wire          clk,
	input  wire          we,
	input  wire [AW-1:0] wa,
	input  wire [DW-1:0] wd,
	input  wire          re,
	input  wire [AW-1:0] ra,
	output reg  [DW-1:0] q
);
integer i;
generate if (CHECK != 0) begin : g_old
	(* ramstyle = "M20K" *) reg [DW-1:0] mem [0:(1<<AW)-1];
	initial for (i = 0; i < (1<<AW); i = i + 1) mem[i] = FILL;
	always @(posedge clk) begin
		if (re) q <= mem[ra];
		if (we) mem[wa] <= wd;
	end
end
else begin : g_any
	(* ramstyle = "M20K, no_rw_check" *) reg [DW-1:0] mem [0:(1<<AW)-1];
	initial for (i = 0; i < (1<<AW); i = i + 1) mem[i] = FILL;
	always @(posedge clk) begin
`ifdef STEEL_SDP_X
		if (re) q <= (we && wa == ra) ? ~mem[ra] : mem[ra];
`else
		if (re) q <= mem[ra];
`endif
		if (we) mem[wa] <= wd;
	end
end endgenerate
endmodule
`default_nettype wire
