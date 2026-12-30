// SPDX-License-Identifier: GPL-3.0-or-later
// A copy of a few words of a work RAM, written with it: the RAM keeps one read port and stays one set of blocks. The word comes
// without a clock of its own, so the reader's register is the RAM's. Zeros after power-up, as the RAM.
`default_nettype none
module seta_ram_tap #(parameter int AW = 16, parameter logic [AW-1:0] BASE = '0, parameter int LW = 2)
(
	input  wire logic          clk,
	input  wire logic          we_lo, we_hi,
	input  wire logic [AW-1:0] wa,
	input  wire logic   [15:0] wd,
	input  wire logic [LW-1:0] ra,
	output wire logic   [15:0] q
);
(* ramstyle = "MLAB, no_rw_check" *) logic [7:0] lo [0:(1<<LW)-1];
(* ramstyle = "MLAB, no_rw_check" *) logic [7:0] hi [0:(1<<LW)-1];
initial for (int i = 0; i < (1<<LW); i++) begin lo[i] = 8'd0; hi[i] = 8'd0; end
wire [AW-1:0] ofs = wa - BASE;
wire          hit = ofs[AW-1:LW] == '0;
always_ff @(posedge clk) begin
	if (we_lo && hit) lo[ofs[LW-1:0]] <= wd[7:0];
	if (we_hi && hit) hi[ofs[LW-1:0]] <= wd[15:8];
end
assign q = {hi[ra], lo[ra]};
endmodule
`default_nettype wire
