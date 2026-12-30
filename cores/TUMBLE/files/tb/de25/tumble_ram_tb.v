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
// c0: the one-port RAMs' clock enable; no two-port RAM of the core has one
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

// the FIR: the coefficients of the real file, noise at 192 kHz's pace and faster; its outputs on every clock
reg frst=1, smp=0; reg signed [15:0] fl=0, fr=0; wire signed [15:0] gl, gq, nl, nq; integer fc=0, fo=0;
gold_fir    #(.COEFFS("tumble_fir_192k_4k.hex")) gf(.rst(frst),.clk(clk),.sample(smp),.l_in(fl),.r_in(fr),.l_out(gl),.r_out(gq));
jtframe_fir #(.COEFFS("tumble_fir_192k_4k.hex")) nf(.rst(frst),.clk(clk),.sample(smp),.l_in(fl),.r_in(fr),.l_out(nl),.r_out(nq));
always @(negedge clk) begin
    if( !frst ) begin chk( 1'b0, gl[15:8]^gl[7:0], nl[15:8]^nl[7:0], 7 ); if( {gl,gq}!=={nl,nq} ) bad=bad+1; if( gl!=0 ) fo=fo+1; end
    fc=fc+1; smp = fc>=( fc[20] ? 90 : 250 );
    if( smp ) begin fc=0; fl=$random; fr=$random; end
    if( i>100 ) frst = i>90000 && i<90020;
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
    if( bad==0 && cmp>1100000 && fo>100000 ) $display("PASS"); else $display("FAIL");
    $finish;
end
endmodule
