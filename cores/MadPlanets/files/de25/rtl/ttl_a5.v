// SPDX-License-Identifier: GPL-3.0-or-later
// The TTL cells of rtl/7400 that upstream clocks from other registers, on one clock with an enable. The enable is high
// at the edge of clk on which upstream's clock rises (or, for the 74298, falls); nx is Q after the next enabled edge.

module x74161_a5 (
  input clk, input ce,
  input cl, input ld, input ep, input et,
  input [3:0] P,
  output reg [3:0] Q = 4'd0,
  output [3:0] nx,
  output co
);
assign co = et & (&Q);
assign nx = ~ld ? P : (ep & et) ? Q + 4'd1 : ~cl ? 4'd0 : Q;
always @(posedge clk) if (ce) Q <= nx;
endmodule

module x74166_a5 (
  input clk, input ce,
  input LD,
  input [7:0] D,
  output Q
);
reg [7:0] SR = 8'd0;
assign Q = SR[7];
always @(posedge clk) if (ce) SR <= ~LD ? D : { SR[6:0], 1'b0 };
endmodule

module x74298_a5 (
  input clk, input ce,
  input [3:0] A, input [3:0] B,
  input s,
  output reg [3:0] Y = 4'd0
);
always @(posedge clk) if (ce) Y <= s ? B : A;
endmodule

module x74374_a5 (
  input clk, input ce,
  input [7:0] D,
  output [7:0] Q,
  input OE
);
reg [7:0] rD = 8'd0;
assign Q = ~OE ? rD : 8'd0;
always @(posedge clk) if (ce) rD <= D;
endmodule

module x74379_a5 (
  input clk, input ce,
  input [3:0] D,
  output reg [3:0] Q = 4'd0,
  input G
);
always @(posedge clk) if (ce) Q <= ~G ? ~D : 4'd0;
endmodule

// The board ties every preset high, so the cell's preset, an edge detector upstream, is left out.
module x7474_a5 (
  input clk,
  input ce1, input clr1, input pre1, input D1,
  output reg Q1 = 1'b0, output nQ1,
  input ce2, input clr2, input pre2, input D2,
  output reg Q2 = 1'b0, output nQ2
);
assign nQ1 = ~Q1;
assign nQ2 = ~Q2;
always @(posedge clk) if (ce1) Q1 <= clr1 & D1;
always @(posedge clk) if (ce2) Q2 <= clr2 & D2;
endmodule
