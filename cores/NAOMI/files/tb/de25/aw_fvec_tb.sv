// SPDX-License-Identifier: GPL-3.0-or-later
// lockstep: rtl/sh4_fvec.sv's two texts (the DE10's renamed sh4_fvec_ref) on the same operands
module aw_fvec_tb;
reg clk=0; always #5 clk=~clk;
reg rst=1, start=0, ftrv=0, rz=0; reg [127:0] fvn, fvm; reg [511:0] xm;
wire b0,b1,d0,d1; wire [31:0] r0,r1; wire [127:0] q0,q1;
sh4_fvec     u0(.clk(clk),.rst(rst),.start(start),.cancel(1'b0),.ftrv(ftrv),.rz(rz),.fvn(fvn),.fvm(fvm),.xmtrx(xm),.busy(b0),.done(d0),.res(r0),.res4(q0));
sh4_fvec_ref u1(.clk(clk),.rst(rst),.start(start),.cancel(1'b0),.ftrv(ftrv),.rz(rz),.fvn(fvn),.fvm(fvm),.xmtrx(xm),.busy(b1),.done(d1),.res(r1),.res4(q1));
integer n, bad=0, i, seed, m; reg [31:0] w;
function [31:0] op(input integer mode); begin w=$random(seed);
 case (mode) 0: op=w; 1: op={w[31],8'd120+w[26:23],w[22:0]}; 2: op={w[31],8'd126+w[24:23],{23{w[0]}}^(23'd1<<w[5:1])}; 3: op={w[31],8'd127,w[22:0]&{23{w[24]}}&(23'h7fffff<<w[29:25])}; default: op={w[31],w[30]?8'd0:w[29]?8'hff:8'd130,w[28]?23'd0:w[22:0]}; endcase end endfunction
always @(posedge clk) if (!rst) begin if (d0!==d1||b0!==b1||(d0&&r0!==r1)) bad=bad+1; if (d0&&q0!==q1&&ftrv) bad=bad+1; end
initial begin if (!$value$plusargs("seed=%d",seed)) seed=1; if (!$value$plusargs("n=%d",n)) n=100000; repeat(20) @(negedge clk); rst=0;
 for (i=0;i<n;i=i+1) begin @(negedge clk); m=i%5; ftrv=1; rz=$random(seed); start=1;
  for (integer k=0;k<4;k=k+1) begin fvn[32*k+:32]=op(m); fvm[32*k+:32]=op(m); end for (integer k=0;k<16;k=k+1) xm[32*k+:32]=op(m);
  if (i%4==0) ftrv=0; @(negedge clk); start=0; while (!d1) @(negedge clk); end
 $display("%s %0d operations, %0d differ", bad?"FAIL":"PASS", n, bad); $finish; end
endmodule
