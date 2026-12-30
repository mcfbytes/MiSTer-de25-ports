/* SPDX-License-Identifier: GPL-3.0-or-later */

// The game with this board's texts beside the DE10's, on the same clocks and the same made-up ROM: every output of the
// game and every request to the SDRAM is compared on each clock. escapekids_game.py makes game.hex, the CPU's program
`timescale 1ns/1ps
module escapekids_game_tb;
localparam real HALF=10.41667;
reg clk=0, clk_sd=0, clk24=0, clk96=0, rst=1;
reg [2:0] pc=0;
always #(HALF) clk = ~clk;
always @(clk) clk_sd <= #5.555 clk;
always @(posedge clk) begin clk24 <= ~clk24; pc <= pc+3'd1; end
always @(clk) begin clk96 = 1; #(HALF/2) clk96 = 0; end
wire pxl2_cen = pc[1:0]==2'd3, pxl_cen = pc==3'd7;
reg  [ 6:0] joy=7'h7f;

wire [23:0] rgb, grgb;
wire [ 3:0] sync, gsync;
wire [31:0] snd, gsnd;
wire [24:0] cpu, gcpu;
wire [91:0] rq, grq;
half      dut (.clk(clk),.clk_sd(clk_sd),.clk24(clk24),.clk96(clk96),.rst(rst),.pxl2_cen(pxl2_cen),.pxl_cen(pxl_cen),.joy(joy),
               .rgb(rgb),.sync(sync),.snd(snd),.cpu(cpu),.rq(rq));
gold_half gold(.clk(clk),.clk_sd(clk_sd),.clk24(clk24),.clk96(clk96),.rst(rst),.pxl2_cen(pxl2_cen),.pxl_cen(pxl_cen),.joy(joy),
               .rgb(grgb),.sync(gsync),.snd(gsnd),.cpu(gcpu),.rq(grq));

reg  [25:0] rom[0:32767];    // bank, address, value
integer k, n_rom, bad=0, bad_v=0, bad_c=0, bad_s=0, bad_r=0, cmp=0, vis=0, lit=0, moves=0, fr=0, dma=0, irq=0, z=0, wrs=0, unk=0, shad=0;
reg  [31:0] sl=0;
reg         lv=0, dl=0, il=0;
reg  [20:0] at;

function [20:0] key( input [17:0] a ); key = dut.u_chip.key( {1'b0,a[17]}, { 6'd0, a[16:10] }, { 1'b0, a[9:1] } ); endfunction

initial begin
    $readmemh("game.hex", rom);
    n_rom = `ROM_BYTES;
    #1 $power0(escapekids_game_tb);
    $fill(escapekids_game_tb);
    for( k=0; k<n_rom; k=k+1 ) begin
        at = key(rom[k][25:8]);
        if( !dut.u_chip.mv[at] ) begin dut.u_chip.mem[at]=0; gold.u_chip.mem[at]=0; end
        if( rom[k][8] ) begin dut.u_chip.mem[at][15:8] = rom[k][7:0]; gold.u_chip.mem[at][15:8] = rom[k][7:0]; end
        else            begin dut.u_chip.mem[at][ 7:0] = rom[k][7:0]; gold.u_chip.mem[at][ 7:0] = rom[k][7:0]; end
        dut.u_chip.mv[at] = 1; gold.u_chip.mv[at] = 1;
    end
    // sprite tiles 100 to 13F are pen 15 all over
    for( k=22'h4000; k<22'h5000; k=k+1 ) begin
        at = dut.u_chip.key( 2'd3, k[21:9], { 1'b0, k[8:0] } );
        dut.u_chip.mem[at] = 16'hffff; dut.u_chip.mv[at] = 1; gold.u_chip.mem[at] = 16'hffff; gold.u_chip.mv[at] = 1;
    end
    // the header's two bits: Escape Kids, four players
    dut.u_game.u_game.esckids = 1; gold.u_game.u_game.esckids = 1;
    #2000 rst = 0;
    // the line counter starts at 0, 512 lines from its first frame: near its end instead, once the registers are written
    #250000 dut.u_game.u_game.u_video.u_k053252.u_vcnt.cnt = 9'h1f0; gold.u_game.u_game.u_video.u_k053252.u_vcnt.cnt = 9'h1f0;
end

always @(posedge clk) begin
    #9;     // before the falling edge
    if( !rst && !dut.init ) begin
        cmp = cmp+1;
        if( {rgb,sync} !== {grgb,gsync} ) bad_v = bad_v+1;
        if( cpu !== gcpu ) bad_c = bad_c+1;
        if( snd !== gsnd ) bad_s = bad_s+1;
        if( rq  !== grq  ) bad_r = bad_r+1;
        if( {rgb,sync,snd,cpu,rq} !== {grgb,gsync,gsnd,gcpu,grq} ) begin
            if( bad<4 ) $display("  at %0t: rgb %h/%h sync %b/%b cpu %h/%h snd %h/%h rq %h/%h", $time, rgb,grgb,sync,gsync,cpu,gcpu,snd,gsnd,rq,grq);
            bad = bad+1;
        end
        if( ^{rgb,sync,snd,cpu}===1'bx ) unk = unk+1;
        if( pxl_cen && sync[3:2]==2'b11 ) begin vis = vis+1; if( rgb!=0 ) lit = lit+1; if( fr>1 && dut.u_game.u_game.u_video.obj_shd!=0 ) shad = shad+1; end
        if( snd!=sl ) moves = moves+1;
        sl = snd;
        if( sync[2] && !lv ) fr = fr+1;
        lv = sync[2];
        if( dl && !dut.u_game.u_game.dma_bsy ) dma = dma+1;
        dl = dut.u_game.u_game.dma_bsy;
        if( il && !dut.u_game.u_game.u_main.irqn_ff ) irq = irq+1;
        il = dut.u_game.u_game.u_main.irqn_ff;
        if( cpu[24] ) wrs = wrs+1;
        if( dut.u_game.u_game.u_video.u_obj.u_draw.u_gate.u_linebuf.is_opaque && !dut.u_game.u_game.u_video.u_obj.u_draw.u_gate.u_linebuf.z_opaque_accept ) z = z+1;
        if( cmp%4096==0 ) joy = {$random};
    end
end

initial begin
    #(`RUN_US*1000.0);
    $display("  compared %0d clocks: picture %0d wrong, CPU %0d, sound %0d, SDRAM requests %0d", cmp, bad_v, bad_c, bad_s, bad_r);
    $display("  %0d frames, %0d visible pixels, %0d with a colour, %0d in a shadow; %0d sprite DMAs, %0d interrupts, %0d pixels hidden by their depth",
             fr, vis, lit, shad, dma, irq, z);
    $display("  %0d clocks with a CPU write, the sound moved %0d times, %0d SDRAM reads, %0d errors of the chip, %0d unknown",
             wrs, moves, dut.reads, dut.errors+gold.errors, unk);
    if( bad!=0 ) $display("DIFFERENT");
    else if( fr<2 || lit<10000 || shad<100 || dma<2 || irq<2 || z<100 || moves<100 || wrs<4000 || unk!=0 ||
        dut.u_game.u_game.u_main.berr_l!==1'b0 || dut.errors+gold.errors!=0 ) $display("IDLE: the run does not show enough");
    else $display("PASS");
    $finish;
end
endmodule
