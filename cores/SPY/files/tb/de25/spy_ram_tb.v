/* SPDX-License-Identifier: GPL-3.0-or-later */

// Each RAM text of the DE25 build beside the DE10 build's (modules named gold_*), on random traffic.
// While a port writes, the DE10 text gives it the old word and the DE25 text the new one: those clocks are not compared
`timescale 1ns/1ps
module test;
localparam AW=5, DW=8;
reg clk=0;
always #5 clk = ~clk;
reg [DW-1:0] d0=0, d1=0;
reg [AW-1:0] a0=0, a1=0;
reg          w0=0, w1=0, c0=1;
// no two-port RAM of the core has a clock enable: c0 is the one-port RAMs'
wire [DW-1:0] g0, g1, n0, n1, gr, nr, gk, nk, gp, np, gh0, gh1, nh0, nh1;
reg  lw0=1, lw1=1, lwr=1, lwk=1;     // the port's last operation was a write
integer i, bad=0, cmp=0, skip=0;

gold_ram_cen     #(.DW(DW),.AW(AW)) gd(.clk0(clk),.cen0(1'b1),.data0(d0),.addr0(a0),.we0(w0),.q0(g0),.clk1(clk),.cen1(1'b1),.data1(d1),.addr1(a1),.we1(w1),.q1(g1));
jtframe_dual_ram_cen #(.DW(DW),.AW(AW)) nd(.clk0(clk),.cen0(1'b1),.data0(d0),.addr0(a0),.we0(w0),.q0(n0),.clk1(clk),.cen1(1'b1),.data1(d1),.addr1(a1),.we1(w1),.q1(n1));
gold_sram    #(.DW(DW),.AW(AW)) gs(.clk(clk),.cen(c0),.data(d0),.addr(a0),.we(w0),.q(gr));
jtframe_ram  #(.DW(DW),.AW(AW)) ns(.clk(clk),.cen(c0),.data(d0),.addr(a0),.we(w0),.q(nr));
gold_sram    #(.DW(DW),.AW(AW),.CEN_RD(1)) gc(.clk(clk),.cen(c0),.data(d0),.addr(a0),.we(w0),.q(gk));
jtframe_ram  #(.DW(DW),.AW(AW),.CEN_RD(1)) nc(.clk(clk),.cen(c0),.data(d0),.addr(a0),.we(w0),.q(nk));
gold_rpwp        #(.DW(DW),.AW(AW)) gw(.clk(clk),.rd_addr(a1),.dout(gp),.wr_addr(a0),.din(d0),.we(w0));
jtframe_rpwp_ram #(.DW(DW),.AW(AW)) nw(.clk(clk),.rd_addr(a1),.dout(np),.wr_addr(a0),.din(d0),.we(w0));
gold_hs  #(.dWidth(DW),.aWidth(AW)) gh(.clk(clk),.addr_a(a0),.d_a(d0),.we_a(w0),.q_a(gh0),.addr_b(a1),.d_b(d1),.we_b(w1),.q_b(gh1));
dpram_hs #(.dWidth(DW),.aWidth(AW),.DE25_TDP(1)) nh(.clk(clk),.addr_a(a0),.d_a(d0),.we_a(w0),.q_a(nh0),.addr_b(a1),.d_b(d1),.we_b(w1),.q_b(nh1));

task chk( input skp, input [DW-1:0] g, input [DW-1:0] n, input integer id );
    if( skp ) skip = skip+1;
    else begin
        cmp = cmp+1;
        if( g!==n ) begin
            bad = bad+1;
            if( bad<9 ) $display("  RAM %0d at %0t: %h, and %h in the DE10 build", id, $time, n, g);
        end
    end
endtask

// the credits' ROM: every address on both ports, the enable coming and going
wire [5:0] kuc, kgc; wire [4:0] kuf, kgf; reg [11:0] ma=0; reg [5:0] ro=0; reg [7:0] fa=0; reg ce=1;
credits_rom  cn(.clk(clk),.ce(ce),.map_addr(ma),.row(ro),.font_addr(fa),.cell_q(kuc),.font_q(kuf));
gold_credits cg(.clk(clk),.ce(ce),.map_addr(ma),.row(ro),.font_addr(fa),.cell_q(kgc),.font_q(kgf));
always @(negedge clk) begin
    if( ^{kgc,kgf}!==1'bx ) chk( 1'b0, {kgc[5:3]^kgc[2:0],kgf}, {kuc[5:3]^kuc[2:0],kuf}, 7 );
    if( ^kgc!==1'bx && kuc!==kgc ) bad=bad+1;
    if( ce ) begin ma=ma+1; fa=fa+1; if( fa==0 ) ro=ro+1; end
    ce = $random%4!=0;
end

// the sound CPU's bus: an address stands for 12 clocks and more; the byte is looked at from the third
reg swr_n=0, srst=1, mreq=1, srd=1, swr=1; reg [15:0] sa=16'h8000; reg [7:0] sd=0; wire [7:0] sg, sn; integer sc=0;
`define BUS .clk(clk),.reset(srst),.irq_reset(srst),.pause(1'b0),.cpu_addr(sa),.cpu_dout(sd),.mreq_n(mreq),.iorq_n(1'b1),.m1_n(1'b1),.rd_n(srd),.wr_n(swr), \
    .main_latch(8'h5a),.main_irq(1'b0),.rom_data(8'h33),.rom_ok(1'b1),.ym_data(8'h44)
gold_bus      bg(`BUS,.cpu_din(sg));
spy_sound_bus bn(`BUS,.cpu_din(sn));
always @(negedge clk) begin
    if( !srd && sc>1 && sg[0]!==1'bx ) chk( 1'b0, sg, sn, 8 );
    sc=sc+1;
    if( sc==4 && !mreq ) begin if( swr_n ) swr=0; end
    if( sc>12 ) begin
        sc=0; srst=0; swr=1; mreq=0; swr_n=$random; srd=swr_n; sd=$random;
        sa=$random%4==0 ? $random : 16'h8000 | ($random & 16'h003f);
    end
end

initial begin
    for( i=0; i<(1<<AW); i=i+1 ) begin   // the same start for all
        @(negedge clk) a0=i; d0=i*7; w0=1; a1=i+3; w1=0;
        c0=1;
    end
    for( i=0; i<200000; i=i+1 ) begin
        @(posedge clk);
        lw0 = w0; lw1 = w1;
        if( c0 ) lwk = w0;
        lwr = c0 && w0;
        @(negedge clk);
        chk( lw0, g0, n0, 0 ); chk( lw1, g1, n1, 1 );
        chk( lwr, gr, nr, 2 ); chk( lwk, gk, nk, 3 );
        chk( 1'b0, gp, np, 4 );
        chk( 1'b0, gh0, nh0, 5 ); chk( 1'b0, gh1, nh1, 6 );
        a0=$random; a1= $random%4==0 ? a0 : $random; d0=$random; d1=$random;
        w0=$random%3==0; w1=$random%3==0; c0=$random%4!=0;
`ifndef BOTH    // the DE10 text's own answer to two writes to one word depends on the simulator
        if( w0 && w1 && a0==a1 ) w0=0;
`endif
    end
    $display("compared %0d words, %0d wrong, %0d after an own write left out", cmp, bad, skip);
    if( bad==0 && cmp>1100000 ) $display("PASS"); else $display("FAIL");
    $finish;
end
endmodule
