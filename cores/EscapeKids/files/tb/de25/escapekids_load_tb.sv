/* SPDX-License-Identifier: GPL-3.0-or-later */

// A ROM load from DDR through the core's loader (jtframe_mister_dwnld, jtframe_dwnld) into an SDRAM that acknowledges a
// write after 3 to 9 clocks and stops for 220 clocks in every 900. Each word must arrive once, in order and right
`timescale 1ns/1ps
module test;
localparam LEN=`LEN, HEAD=4;
reg clk=0, rst=1, dl=0, rdy=0, ack=0, prdy=0;
always #10.4167 clk = ~clk;
reg  [26:0] ha=0;
reg  [63:0] q=0;
wire        ow, rom, rd, pwe, prom, hdr, hw;
wire [ 7:0] od, bc, ovfl;
wire [26:0] oa;
wire [28:0] da;
wire [21:0] pa;
wire [15:0] pd;
wire [ 1:0] pm, pb;

jtframe_mister_dwnld u_ddr(
    .rst(rst), .clk(clk), .prog_we(pwe), .prog_rdy(prdy), .hps_download(dl), .hps_upload(1'b0), .hps_index(8'd0),
    .hps_wr(1'b0), .hps_addr(ha), .hps_dout(8'd0), .hps_wait(hw), .ioctl_rom(rom), .ioctl_wr(ow), .ioctl_addr(oa), .ioctl_dout(od),
    .dwnld_busy(rom|pwe), .status(32'd0),
    .ddram_busy(1'b0), .ddram_burstcnt(bc), .ddram_addr(da), .ddram_dout(q), .ddram_dout_ready(rdy), .ddram_rd(rd));
jtframe_dwnld #(.SDRAMW(23),.HEADER(HEAD),.BA1_START(27'h1000),.BA2_START(27'h2000),.BA3_START(27'h3000),.PROM_START(27'h6e0000),.SWAB(1)) u_dwn(
    .clk(clk), .ioctl_rom(rom), .ioctl_addr(oa), .ioctl_dout(od), .ioctl_wr(ow),
    .gfx4_en(1'b0), .gfx8_en(1'b0), .gfx16_en(1'b0), .gfx16b_en(1'b0), .gfx16c_en(1'b0),
    .prog_addr(pa), .prog_data(pd), .prog_mask(pm), .prog_we(pwe), .prog_rd(), .prog_ba(pb), .prom_we(prom), .header(hdr),
    .ovfl_cnt(ovfl), .sdram_ack(ack));

function [7:0] v( input [26:0] a ); v = a[7:0]*8'd7 ^ a[15:8]*8'd3 ^ a[23:16] ^ 8'h35; endfunction
integer    c=0, w=0, bad=0, wt=5, t=0, b, i, last=0;
reg [26:0] at, from;
always @(posedge clk) begin
    t = t+1;
    ack <= 0; prdy <= 0;
    if( c==0 && pwe && !ack && t%900>=220 ) begin c=1; wt = 3+$urandom%7; end
    else if( c>0 ) c = c+1;
    if( c==wt ) begin
        ack <= 1;
        at = { 5'd0, pa[21:0], 1'b0 } + pb*27'h1000 + HEAD;
        if( at!=HEAD+w*2 || pm!=0 || pd!={ v(at+1), v(at) } ) begin
            if( bad<4 ) $display("  word %0d: address %h, data %h, mask %b", w, at, pd, pm);
            bad = bad+1;
        end
        w = w+1; last = t;
    end
    if( c==wt+5 ) begin prdy <= 1; c = 0; end
end
always begin    // the DDR: 60 clocks, then a word a clock
    @(posedge clk) if( rd ) begin
        from = { da[23:0], 3'd0 };
        repeat(60) @(posedge clk);
        for( i=0; i<bc; i=i+1 ) begin
            #1 rdy = 1;
            for( b=0; b<8; b=b+1 ) q[b*8+:8] = v(from+i*8+b);
            @(posedge clk);
        end
        #1 rdy = 0;
    end
end
initial begin
    #200 rst = 0;
    #200 dl = 1;
    #400 ha = LEN+`ADDS;    // hps_io's address at the end of a download without data
    @(posedge clk) #1 dl = 0;
    #100;
    while( rom && t-last<20000 ) @(posedge clk);
    #20000 $display("  %0d of %0d words in %0d clocks, %0d wrong, %0d lost in the queue%0s", w, (LEN-HEAD)/2, t, bad, ovfl, rom ? ", the loader stands still" : ".");
    if( !rom && bad==0 && ovfl==0 && w==(LEN-HEAD)/2 ) $display("PASS"); else $display("FAIL");
    $finish;
end
endmodule
