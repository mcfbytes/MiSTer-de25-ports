// SPDX-License-Identifier: GPL-3.0-or-later
// One write port, one read port, one clock, in M20K: the read answers one clock later, with the old word
// when the same word is written. No reset, no enable (de25/NOTES.md, "RAMs").
module sdp_a5 #(parameter integer AW=13, DW=8, WORDS=1<<AW)(
 input logic clk,we,
 input logic [AW-1:0] wa,
 input logic [DW-1:0] d,
 input logic [AW-1:0] ra,
 output logic [DW-1:0] q
);
 (* ramstyle = "M20K" *) logic [DW-1:0] mem[0:WORDS-1];
 always_ff @(posedge clk) begin
  if(we)mem[wa]<=d;
  q<=mem[ra];
 end
endmodule
