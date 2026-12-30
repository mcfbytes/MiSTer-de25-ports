// SPDX-License-Identifier: GPL-3.0-or-later
// The DE25 RAMs beside what the DE10 builds: dualport_ram's own DE10 text, and models of the DE10's altsyncram
// forms (single_ref, obj_ref; altsyncram itself is not simulated). A read during a write on the same port of an
// altsyncram form is DONT_CARE and not compared, nor is one port reading what the other writes in that clock.
`timescale 1ns/1ps
module single_ref #(parameter W = 8, A = 8) (input clk, input wren, input [A-1:0] addr, input [W-1:0] data,
    output reg [W-1:0] q_unreg, output reg [W-1:0] q_reg, output reg dc, output reg dc_reg);
    reg [W-1:0] ram[0:2**A-1];
    always @(posedge clk) begin
        if (wren) ram[addr] <= data;
        q_unreg <= ram[addr]; q_reg <= q_unreg; dc <= wren; dc_reg <= dc;
    end
endmodule

module irem_ram_tb;
    reg clk = 0;
    always #5 clk = ~clk;
    localparam A = 5, W = 8;
    reg [A-1:0] a = 0, b = 0;
    reg [W-1:0] da = 0, db = 0;
    reg wa = 0, wb = 0;
    wire [W-1:0] xa, xb, ya, yb, s25, u25, sref, uref;
    wire dc, dcr;
    dualport_ram      #(W, A) d25(.clock_a(clk), .wren_a(wa), .address_a(a), .data_a(da), .q_a(xa),
                                  .clock_b(clk), .wren_b(wb), .address_b(b), .data_b(db), .q_b(xb));
    dualport_ram_de10 #(W, A) d10(.clock_a(clk), .wren_a(wa), .address_a(a), .data_a(da), .q_a(ya),
                                  .clock_b(clk), .wren_b(wb), .address_b(b), .data_b(db), .q_b(yb));
    singleport_ram       #(.width(W), .widthad(A), .name("R")) s(.clock(clk), .wren(wa), .address(a), .data(da), .q(s25));
    singleport_unreg_ram #(.width(W), .widthad(A), .name("U")) u(.clock(clk), .wren(wa), .address(a), .data(da), .q(u25));
    single_ref #(W, A) ref1(.clk(clk), .wren(wa), .addr(a), .data(da), .q_unreg(uref), .q_reg(sref), .dc(dc), .dc_reg(dcr));

    reg [10:0] oa = 0;
    reg owe = 0;
    reg [15:0] od = 0;
    wire [15:0] oq;
    wire [63:0] oq64;
    objram o(.clk(clk), .addr(oa), .we(owe), .data(od), .q(oq), .q64(oq64));
    reg [63:0] oref[0:511], oreg;
    reg odc;
    always @(posedge clk) begin
        if (owe) oref[oa[10:2]][16*oa[1:0] +: 16] <= od;
        oreg <= oref[oa[10:2]]; odc <= owe;
    end

    integer i, bad = 0, n = 0;
    reg clash = 0;
    always @(posedge clk) clash <= (wa | wb) & (a == b);
    task cmp(input [63:0] got, input [63:0] want, input [8*8-1:0] what);
        begin
            n = n + 1;
            if (got !== want) begin bad = bad + 1; if (bad <= 8) $display("FAIL %0s at %0t: %h for %h", what, $time, got, want); end
        end
    endtask
    always @(negedge clk) if (i > 3000) begin
        if (!clash) begin cmp(xa, ya, "dual a"); cmp(xb, yb, "dual b"); end
        if (!dc)  cmp(u25, uref, "unreg");
        if (!dcr) cmp(s25, sref, "reg");
        if (!odc) begin cmp(oq64, oreg, "obj64"); cmp(oq, oreg[16*oa[1:0] +: 16], "obj16"); end
    end
    initial begin
        // every word written first, so that nothing compared is unknown
        for (i = 0; i < 60000; i = i + 1) begin
            @(posedge clk); #1;
            a  = i < 2048 ? i : $urandom;        b  = i < 2048 ? i + 7 : $urandom;
            da = $urandom;                       db = $urandom;
            wa = i < 2048 || $urandom % 3 == 0;  wb = i >= 2048 && $urandom % 3 == 0;
            if (wa && wb && a == b) wb = 0;
            oa = i < 2048 ? i : $urandom % 64;   od = $urandom; owe = i < 2048 || $urandom % 3 == 0;
        end
        $display("%0d comparisons, %0d wrong", n, bad);
        if (bad == 0 && n > 200000) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
