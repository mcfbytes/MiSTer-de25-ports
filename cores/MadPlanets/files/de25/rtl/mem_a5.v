// SPDX-License-Identifier: GPL-3.0-or-later
// The core's memories for Agilex 5: dpram, ram and x74189 have upstream's names and ports, and this file is listed in place
// of rtl/dpram.v, rtl/ram.v and rtl/7400/x74189.v.

// One write port and two read ports, each a simple dual-port M20K: a read during a write gives the old word, as upstream's
// text does. doutb is a second copy, built with DOUTB 1 only (E7); it reads 0 otherwise.
module dpram #(parameter addr_width=16, parameter data_width=8, parameter DOUTB=0) (
  input clk,
  input [addr_width-1:0] addr,
  output [data_width-1:0] dout,
  input ce,
  input oe,

  input we,
  input [addr_width-1:0] waddr,
  input [data_width-1:0] wdata,
  output [data_width-1:0] doutb
);

(* ramstyle = "M20K" *) reg [data_width-1:0] memory[(1<<addr_width)-1:0];
reg [data_width-1:0] d;

assign dout = ~ce & ~oe ? d : {data_width{1'b0}};

always @(posedge clk) begin
  if (we) memory[waddr] <= wdata;
  d <= memory[addr];
end

generate
if (DOUTB) begin : copy
  (* ramstyle = "M20K" *) reg [data_width-1:0] memory_b[(1<<addr_width)-1:0];
  reg [data_width-1:0] db;
  always @(posedge clk) begin
    if (we) memory_b[waddr] <= wdata;
    db <= memory_b[waddr];
  end
  assign doutb = db;
end else begin : none
  assign doutb = {data_width{1'b0}};
end
endgenerate

endmodule

// The colour RAM: rtl/dpram.v with 16 words of 4 bits, with an enable. In registers.
module cram_a5 (
  input clk, input en,
  input [3:0] addr,
  output [3:0] dout,
  input ce, input oe,
  input we,
  input [3:0] waddr,
  input [3:0] wdata
);
(* ramstyle = "logic" *) reg [3:0] memory[15:0];
reg [3:0] d = 4'd0;
assign dout = ~ce & ~oe ? d : 4'd0;
always @(posedge clk) if (en) begin
  if (we) memory[waddr] <= wdata;
  d <= memory[addr];
end
endmodule

// rtl/ram.v with an enable: it writes or reads, never both in one clock.
module ram_en_a5 #(parameter addr_width=8, parameter data_width=4) (
  input clk, input en,
  input [data_width-1:0] din,
  input [addr_width-1:0] addr,
  input cs, input oe, input wr,
  output [data_width-1:0] Q
);
(* ramstyle = "M20K" *) reg [data_width-1:0] memory[(1<<addr_width)-1:0];
reg [data_width-1:0] dout;
assign Q = ~oe & ~cs ? dout : {data_width{1'b0}};
always @(posedge clk) if (en & ~cs) begin
  if (~wr) memory[addr] <= din;
  else dout <= memory[addr];
end
endmodule

module ram #(parameter addr_width=16, parameter data_width=8) (
  input clk,
  input [data_width-1:0] din,
  input [addr_width-1:0] addr,
  input cs, input oe, input wr,
  output [data_width-1:0] Q
);
ram_en_a5 #(.addr_width(addr_width), .data_width(data_width)) mem(.clk(clk), .en(1'b1), .din(din), .addr(addr), .cs(cs), .oe(oe),
  .wr(wr), .Q(Q));
endmodule

// 16 words of 4 bits, in registers
module x74189 (
  input clk,
  input [3:0] din,
  input [3:0] addr,
  input cs, input wr,
  output [3:0] Q
);
(* ramstyle = "logic" *) reg [3:0] memory[15:0];
reg [3:0] dout = 4'd0;
assign Q = ~cs ? dout : 4'd0;
always @(posedge clk) if (~cs) begin
  if (~wr) memory[addr] <= ~din;
  else dout <= memory[addr];
end
endmodule
