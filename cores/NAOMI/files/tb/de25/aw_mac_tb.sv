// SPDX-License-Identifier: GPL-3.0-or-later
// int_pipe_pkg.sv's accumulated_result and int_pipe.sv's word product, the DE25 text (newp) against the DE10's (oldp)
module aw_mac_tb;
integer i,bad=0,seed=1; reg [31:0] a,b; reg sg; reg [63:0] acc; reg signed [63:0] p; reg w,s;
function [63:0] rn(input integer m); begin rn={$random(seed),$random(seed)}; case(m) 0:; 1: rn={{17{rn[47]}},rn[46:0]}; 2: rn={{16{rn[63]}},{40{rn[62]}},rn[7:0]}; 3: rn={{33{rn[31]}},rn[30:0]}; default: rn={{17{rn[0]}},{40{~rn[0]}},rn[6:0]}; endcase end endfunction
wire signed [31:0] ps=$signed(a[15:0])*$signed(b[15:0]); wire [31:0] pu=a[15:0]*b[15:0];
wire [63:0] we= sg?{{32{ps[31]}},ps}:{32'd0,pu};
wire [31:0] nu=32'($signed({sg&a[15],a[15:0]})*$signed({sg&b[15],b[15:0]})); wire [63:0] ne={{32{sg&nu[31]}},nu};
initial begin for(i=0;i<3000000;i=i+1) begin a=$random(seed);b=$random(seed); if(i%7==0) a[15:0]=16'h8000; if(i%5==0) b[15:0]=16'h8000; sg=$random(seed); w=$random(seed); s=$random(seed); acc=rn(i%5); p=rn($random(seed)&3); if(w) p={{32{p[31]}},p[31:0]}; #1;
 if (we!==ne) bad=bad+1; if (oldp::accumulated_result(acc,p,w,s)!==newp::accumulated_result(acc,p,w,s)) bad=bad+1; end
 $display("%s mac %0d cases, %0d differ",bad?"FAIL":"PASS",i,bad); $finish; end
endmodule
