/* SPDX-License-Identifier: GPL-3.0-or-later */

// The DE25 build's de25_top against the framework's bench HPS and the strict SDRAM chip, from JTFRAME's de25 target.
// The host releases the fabric, reads CONF_STR, loads a made-up ROM both ways and sends the MRA's other files and the inputs.
// escapekids_top.py writes load.hex: for each byte of the ROM file its region bit, its address and its value
`timescale 1ns/1ps
`default_nettype none

// de25_pll_core as de25/core_mhz makes it: the base clock, its half, its double and the SDRAM's
module de25_pll_core(input wire refclk, input wire rst, output reg outclk_0, output reg outclk_1, output reg outclk_2,
                     output reg outclk_3, output reg locked);
localparam real HALF=250.0/`TB_BASE_MHZ;    // half a period of the double clock
reg [1:0] n=0;
initial begin
    { outclk_0, outclk_1, outclk_2, outclk_3, locked } = 0;
    wait( rst===1'b0 );
    @(posedge refclk);
    fork
        #300 locked = 1;
        forever begin
            #(HALF);
            if( !outclk_2 ) begin
                n = n+2'd1;
                { outclk_1, outclk_0 } = { n[1:0]==1 ? 1'b1 : n[1:0]==3 ? 1'b0 : outclk_1, n[0] };
            end
            outclk_2 = ~outclk_2;
        end
    join
end
always @(outclk_0) outclk_3 <= #(`TB_SDRAM_NS) outclk_0;
endmodule

module escapekids_top_tb;

reg CLOCK2_50=0, CLOCK1_50=0;
always #10 CLOCK2_50 = ~CLOCK2_50;
always #10 CLOCK1_50 = ~CLOCK1_50;
wire cam_scl, cam_sda, hdmi_scl, hdmi_sda;
pullup(cam_scl);  pullup(cam_sda);
pullup(hdmi_scl); pullup(hdmi_sda);

wire [12:0] sa;
wire [15:0] sdq;
wire [ 1:0] sba;
wire        dqml, dqmh, nwe, ncas, nras, ncs, ncs2, sck, cke;
tri         tx_de, tx_hs, tx_vs;
wire [23:0] tx_d;

de25_top #(.INIT_HOLD(21'd2000)) dut(
    .CLOCK2_50(CLOCK2_50), .CLOCK1_50(CLOCK1_50),
    .CAM_I2C_SCL(cam_scl), .CAM_I2C_SDA(cam_sda),
    .KEY(2'b11), .SW(4'd0), .LED(),
    .SDRAM_A(sa), .SDRAM_DQ(sdq), .SDRAM_BA(sba), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh),
    .SDRAM_nWE(nwe), .SDRAM_nCAS(ncas), .SDRAM_nRAS(nras), .SDRAM_nCS(ncs), .SDRAM_nCS2(ncs2),
    .SDRAM_CLK(sck), .SDRAM_CKE(cke),
    .HDMI_TX_CLK(), .HDMI_TX_D(tx_d), .HDMI_TX_DE(tx_de), .HDMI_TX_HS(tx_hs), .HDMI_TX_VS(tx_vs), .HDMI_TX_INT(1'b1),
    .HDMI_I2C_SCL(hdmi_scl), .HDMI_I2C_SDA(hdmi_sda),
    .HDMI_MCLK(), .HDMI_SCLK(), .HDMI_LRCLK(), .HDMI_I2S()
);

// the pads: 1.5 ns each way
wire        oe = `FRAME.u_board.u_sdram.u_sdram.dq_oe;
reg         ck_p=0, oe_p=0, cke_p=0;
reg  [ 3:0] cm_p=4'hf;
reg  [16:0] ad_p=0;
integer     errors, reads, writes, acts, refreshes, long_acts;
always @(sck) ck_p <= #1.5 sck;
always @*  begin cm_p <= #2 { ncs, nras, ncas, nwe }; ad_p <= #2 { sba, dqmh, dqml, sa }; oe_p <= #2 oe; cke_p <= #2 cke; end
sdram_strict #(.ROWS_SIM(9),.ROWS_ALL(1)) u_chip(
    .clk(ck_p), .cke(cke_p), .ncs(cm_p[3]), .nras(cm_p[2]), .ncas(cm_p[1]), .nwe(cm_p[0]),
    .a(ad_p[12:0]), .ba(ad_p[16:15]), .dqm(ad_p[14:13]), .dq(sdq), .fpga_oe(oe),
    .errors(errors), .reads(reads), .writes(writes), .acts(acts), .refreshes(refreshes), .long_acts(long_acts)
);

localparam [28:0] STAT=29'h1_000C, DDRCTL=29'h1_0010, FCTRL=29'h1_0014, GPO=29'h1_0100, GPI=29'h1_0104;
localparam [31:0] IOVIEW=32'h8000_0000, UIO=32'h0010_0000, FIO=32'h0004_0000, STROBE=32'h0002_0000;
integer fails=0, poll_max=5000;

task check( input string what, input ok );
    if( ok===1'b1 ) $display("  ok %s", what);
    else begin $display("FAIL %s", what); fails = fails+1; end
endtask
task automatic rd( input [28:0] a, output [31:0] d ); dut.hps.lw_read(a, d); endtask
task automatic wr( input [28:0] a, input [31:0] d );  dut.hps.lw_write(a, d, 4'hF); endtask

// a word of the four-phase link, as Main's fpga_spi sends it
task automatic spi_w( input [31:0] base, input [15:0] din, output [15:0] reply );
    reg [31:0] g;
    integer n, ph;
    begin
        wr(GPO, base|din);
        for( ph=1; ph>=0; ph=ph-1 ) begin
            wr(GPO, base|din|(ph ? STROBE : 0));
            n=0; g = ph ? 0 : 32'h0002_0000;
            while( g[17]!==ph[0] ) begin
                rd(GPI, g); n=n+1;
                if( n>poll_max ) begin $display("FAIL link: ack stuck at word %h", din); $finish; end
            end
        end
        reply = g[15:0];
    end
endtask


// the ROM bytes of the link, { region, address, value }, and those the host leaves in DDR
reg [39:0] load[0:`TB_BYTES-1];
initial $readmemh({`TB_OUT,"/load.hex"}, load);
localparam DDR_BYTES=1284, HEAD=`JTFRAME_HEADER;
function automatic [7:0] ddr_rom( input [26:0] a );
    ddr_rom = a==0 ? 8'd3 : a==1 ? 8'd1 : a<HEAD ? 8'd0 : a[7:0]*8'd7 ^ {a[8],a[14:8]} ^ 8'h35;
endfunction
function automatic [255:0] ddr_line( input [39:0] a );
    for( int b=0; b<32; b=b+1 ) ddr_line[b*8+:8] = ddr_rom( {a[26:5], b[4:0]} );
endfunction

reg [15:0] r;
reg [31:0] d;
reg [8*8192-1:0] cs;
reg        quick;
integer    k, bad, strlen, to, fc, n, t0, w0, w_now, maxwait=0, sent;

// not connected, as in the framework's Template: synthesis reads 0, a simulator Z
initial force `FRAME.u_hps_io.EXT_BUS[32] = 1'b0;

// where rom byte a (header left out) must be in the chip, and what is there
function automatic [20:0] at_of( input [26:0] a );
    reg [26:0] o;
    reg [ 1:0] b;
    reg [21:0] w;
    begin
        b  = a>=`JTFRAME_BA3_START ? 2'd3 : a>=`JTFRAME_BA2_START ? 2'd2 : a>=`JTFRAME_BA1_START ? 2'd1 : 2'd0;
        o  = a - (b==3 ? `JTFRAME_BA3_START : b==2 ? `JTFRAME_BA2_START : b==1 ? `JTFRAME_BA1_START : 0);
        w  = o[22:1];
        at_of = u_chip.key( b, w[9+:13], { w[21], w[8:0] } );
    end
endfunction
function automatic [7:0] in_chip( input [26:0] a );
    in_chip = !u_chip.mv[at_of(a)] ? 8'hxx : a[0] ? u_chip.mem[at_of(a)][15:8] : u_chip.mem[at_of(a)][7:0];
endfunction
task poke( input [26:0] a, input [7:0] v );
    reg [15:0] old;
    begin
        old = { in_chip({a[26:1],1'b1}), in_chip({a[26:1],1'b0}) };
        if( a[0] ) old[15:8] = v; else old[7:0] = v;
        u_chip.mem[at_of(a)] = old;
        u_chip.mv[at_of(a)]  = 1;
    end
endtask
task compare( input [26:0] a, input [7:0] v );
    if( in_chip(a)!==v ) begin
        if( bad<6 ) $display("  ROM byte %h: %h in the SDRAM, not %h", a, in_chip(a), v);
        bad = bad+1;
    end
endtask

task fio_set( input [7:0] index );
    spi_w(IOVIEW|FIO, 16'h0055, r); spi_w(IOVIEW|FIO, {8'd0,index}, r); wr(GPO, IOVIEW);
    spi_w(IOVIEW|FIO, 16'h0053, r); spi_w(IOVIEW|FIO, 16'h00FF, r); wr(GPO, IOVIEW);
endtask
task fio_end;
    spi_w(IOVIEW|FIO, 16'h0053, r); spi_w(IOVIEW|FIO, 16'h0000, r); wr(GPO, IOVIEW);
endtask


task joy( input [15:0] v );
    spi_w(IOVIEW|UIO, 16'h0002, r); spi_w(IOVIEW|UIO, v, r); spi_w(IOVIEW|UIO, 16'h0000, r); wr(GPO, IOVIEW);
endtask
reg [127:0] st=0;
task status( input integer b, input v );
    st[b] = v;
    spi_w(IOVIEW|UIO, 16'h001e, r);
    for( k=0; k<8; k=k+1 ) spi_w(IOVIEW|UIO, st[k*16+:16], r);
    wr(GPO, IOVIEW);
endtask

// the MRA's nvram: the 128 bytes of the EEPROM. The core never asks for a save, on the DE10 neither: the host reads them
`define EEP `EMU.u_game.u_bram_nvram.mem
reg [7:0] nvm[0:127];
task saves;
    begin
        // the CPU runs made-up bytes: hold it, so that the EEPROM is this bench's
        force `EMU.u_game.u_game.u_main.cen_ref = 1'b0;
        for( k=0; k<128; k=k+1 ) nvm[k] = $random;
        fio_set(8'd2);
        spi_w(IOVIEW|FIO, 16'h0054, r);
        for( k=0; k<128; k=k+1 ) spi_w(IOVIEW|FIO, {8'd0,nvm[k]}, r);
        wr(GPO, IOVIEW); fio_end;
        #2000 bad = 0;
        for( k=0; k<128; k=k+1 ) if( `EEP[k]!==nvm[k] ) bad = bad+1;
        check("index 2: the EEPROM is restored", bad==0);
        `EEP[7] = ~nvm[7]; nvm[7] = ~nvm[7];
        spi_w(IOVIEW|FIO, 16'h0055, r); spi_w(IOVIEW|FIO, 16'h0002, r); wr(GPO, IOVIEW);
        spi_w(IOVIEW|FIO, 16'h0053, r); spi_w(IOVIEW|FIO, 16'h00AA, r); wr(GPO, IOVIEW);
        #500 bad = 0;
        spi_w(IOVIEW|FIO, 16'h0054, r);
        for( k=0; k<128; k=k+1 ) begin
            spi_w(IOVIEW|FIO, 16'h0000, r);
            if( r[7:0]!==nvm[k] ) begin
                if( bad<4 ) $display("  nvram byte %0d: %h, not %h", k, r[7:0], nvm[k]);
                bad = bad+1;
            end
        end
        wr(GPO, IOVIEW); fio_end;
        check("the host reads the 128 bytes back, with the changed one", bad==0);
        release `EMU.u_game.u_game.u_main.cen_ref;
    end
endtask

// the core does not reset itself for a load from DDR: the host holds it in reset (status bit 0), as Main does
integer rst_n=0, run_n=0;
always @(posedge `FRAME.clk_rom) if( `FRAME.ioctl_rom===1'b1 && `EMU.prog_we===1'b1 )
    if( `EMU.game_rst===1'b1 ) rst_n = rst_n+1; else run_n = run_n+1;
// 32 large sprites over the whole picture, half of them made smaller, and 224 that are off, through the CPU's port of
// the sprite RAM. The core's own DMA sorts them in the blanking
`define VID `EMU.u_game.u_game.u_video
`define OBJ `VID.u_obj
`define CCU `VID.u_k053252
reg [15:0] ow;
task sprites;
    begin
        for( k=0; k<256*8; k=k+1 ) begin
            case( k%8 )
                0: ow = { k<32*8, 7'h4f, k[10:3] };     // on, square, 128 x 128, its place in the order
                1: ow = k*37;                           // code
                2: ow = (k/8)*32;                       // y
                3: ow = (k/8)*80;                       // x
                4, 5: ow = k%16<8 ? 16'h0020 : 16'h0030;
                6: ow = { 4'd0, k[4:3], 7'd0, k[5:3] }; // shadow and colour
                default: ow = 0;
            endcase
            @(posedge `FRAME.clk_rom); #1;
            force `OBJ.ram_addr = k[11:0]; force `OBJ.ram_din = ow; force `OBJ.ram_we = 2'b11; force `OBJ.ram_cs = 1'b1;
        end
        @(posedge `FRAME.clk_rom); #1;
        release `OBJ.ram_addr; release `OBJ.ram_din; release `OBJ.ram_we; release `OBJ.ram_cs;
        force `OBJ.objcha_n = 1'b1;         // the game sets it: at 0 the CPU has the sprite ROM
        force `OBJ.u_scan.cfg = 8'h18;      // and this register: the DMA on, the zoom's range
    end
endtask
// the K053252's registers, which the game writes: 384 x 264, blanking of 64 pixels and 17 lines (made up)
task ccu( input [3:0] ad, input [7:0] v );
    begin
        @(posedge `FRAME.clk_rom); #1;
        force `CCU.cs = 1'b1; force `CCU.rnw = 1'b0; force `CCU.addr = ad; force `CCU.din = v;
        @(posedge `FRAME.clk_rom); #1;
        release `CCU.cs; release `CCU.rnw; release `CCU.addr; release `CCU.din;
    end
endtask
task timing;
    begin
        ccu(0,8'h01); ccu(1,8'h7f); ccu(2,8'h00); ccu(3,8'h10); ccu(4,8'h00); ccu(5,8'h0f); ccu(6,8'h00); ccu(7,8'h00);
        ccu(8,8'h01); ccu(9,8'h07); ccu(10,8'h05); ccu(11,8'h09); ccu(12,8'h23);
    end
endtask

reg     tab;
integer dma_n=0;
always @(negedge `EMU.u_game.u_game.dma_bsy) dma_n = dma_n+1;
integer vs_n=0, hs_n=0, de_n=0, bk[0:3], bi, lvbl_n=0, rd0;
always @(posedge `EMU.vs)     vs_n = vs_n+1;
always @(posedge `EMU.LVBL)   lvbl_n = lvbl_n+1;
always @(posedge `EMU.VGA_HS) hs_n = hs_n+1;
always @(posedge `EMU.VGA_DE) de_n = de_n+1;
always @(posedge `FRAME.clk_rom) for( bi=0; bi<4; bi=bi+1 )
    if( `FRAME.ba_ack[bi] && `FRAME.ba_rd[bi] ) bk[bi] = bk[bi]+1;
// the length of a line and of its visible part, in pixels
integer  px=0, px_line=0, px_de=0, px_dl=0, crop=0, crop_dl=0;
integer  bad_x=0, lit=0, lit_n=0;
reg      hl=0;
always @(posedge `EMU.clk_sys) if( `EMU.pxl_cen ) begin
    if( `EMU.hs && !hl ) begin px_line = px; px = 0; if( lit>0 ) lit_n = lit_n+1; lit = 0; px_dl = px_de; px_de = 0; crop_dl = crop; crop = 0; end
    hl = `EMU.hs; px = px+1;
    if( `EMU.LHBL && `EMU.LVBL ) px_de = px_de+1;
    if( dut.sys_top.emu.VGA_DE===1'b1 ) crop = crop+1;
    if( `EMU.VGA_DE===1'b1 ) begin
        if( ^{`EMU.VGA_R, `EMU.VGA_G, `EMU.VGA_B}===1'bx ) bad_x = bad_x+1;
        else if( {`EMU.VGA_R, `EMU.VGA_G, `EMU.VGA_B}!=0 ) lit = lit+1;
    end
end

initial begin
    dut.rst_release.release_ns = 3000.0;
    #0 $power0(dut.sys_top.emu);
    if( $test$plusargs("clocks") ) begin
        $blocks(dut.sys_top.emu);
        #40000 check("every RAM with two ports has one clock", `FRAME.clk_rom!==1'bx);
        if( fails==0 ) $display("PASS escapekids_top");
        $finish;
    end
    #1000 dut.hps.hrst = 1'b0;
    wait( dut.ninit_done===1'b0 );
    repeat(40) @(posedge CLOCK2_50);
    dut.hps.load_handshake(to, fc);
    check("the firmware's handshake", to==0);
    wr(FCTRL, 32'd1);
    n=0; d=0;
    while( d[2]!==1'b1 && n<4000 ) begin rd(STAT, d); n=n+1; end
    check("the fabric is released", d[2]);
    wr(DDRCTL, 32'd1);  // until the host sets this, the framework answers every DDR read with zeros
    wr(GPO, IOVIEW);
    #60000;     // the core's reset, 2000 cycles here
    strlen = `FRAME.u_hps_io.STRLEN;
    cs     = `FRAME.u_hps_io.CONF_STR;
    spi_w(IOVIEW|UIO, 16'h0014, r);
    bad = 0;
    for( k=1; k<=strlen+1; k=k+1 ) begin
        spi_w(IOVIEW|UIO, 16'h0000, r);
        if( r[7:0] !== (k<=strlen ? cs[(strlen-k)*8+:8] : 8'h00) ) begin
            if( bad<4 ) $display("  byte %0d: %h, not %h", k, r, cs[(strlen-k)*8+:8]);
            bad = bad+1;
        end
    end
    wr(GPO, IOVIEW);
    $display("  CONF_STR: %0d bytes, %0d wrong", strlen, bad);
    check("CONF_STR read over the link", bad==0 && strlen>20);


    wait( `FRAME.u_board.sdram_init===1'b0 );
    status(0, 1'b1);
    quick = $test$plusargs("quick");
    // +quick: the program goes straight into the chip, and the loads and saves are left out
    if( quick ) for( k=0; k<`TB_BYTES; k=k+1 ) if( load[k][39] ) poke( load[k][8+:27]-HEAD, load[k][7:0] );
    if( quick ) begin `EMU.u_game.u_game.esckids = 1; `EMU.u_game.u_game.cabinet_2p = 1; end
    if( !quick ) begin
    // the ROM through DDR: the host gives the length alone
    spi_w(IOVIEW|FIO, 16'h0055, r); spi_w(IOVIEW|FIO, 16'h0000, r); wr(GPO, IOVIEW);
    spi_w(IOVIEW|FIO, 16'h0053, r); spi_w(IOVIEW|FIO, 16'h00FF, r);
    spi_w(IOVIEW|FIO, DDR_BYTES[15:0], r); spi_w(IOVIEW|FIO, 16'h0000, r); wr(GPO, IOVIEW);
    #2000 w0 = writes;
    poll_max = 200000; t0 = $rtoi($realtime);
    spi_w(IOVIEW|FIO, 16'h0053, r); spi_w(IOVIEW|FIO, 16'h0000, r); wr(GPO, IOVIEW);
    poll_max = 5000;
    $display("  DDR load: %0d bytes in %0d us", DDR_BYTES, ($rtoi($realtime)-t0)/1000);
    #5000 check("DDR load: it ends", !`FRAME.ioctl_rom && !`FRAME.hps_download);
    $display("  DDR load: clocks with a write, %0d in reset, %0d out of it", rst_n, run_n);
    check("the game is in reset while the loader writes", rst_n>600 && run_n==0);
    bad = 0;
    for( k=0; k<DDR_BYTES-HEAD; k=k+1 ) compare( k[26:0], ddr_rom(k[26:0]+HEAD) );
    $display("  DDR load: %0d writes of a word, %0d bytes wrong", writes-w0, bad);
    check("DDR load: every byte is in the SDRAM, each word written once", bad==0 && writes-w0==(DDR_BYTES-HEAD)/2);

    // ROM bytes over the link, then at the OCRAM player's fastest pace: 7 free clocks after each strobe
    fio_set(8'd0);
    #1000 check("hps_io starts the download", `FRAME.hps_download);
    w0 = writes; sent = 0;
    spi_w(IOVIEW|FIO, 16'h0054, r);
    for( k=0; k<256; k=k+1 ) spi_w(IOVIEW|FIO, {8'd0,load[k][7:0]}, r);
    wr(GPO, IOVIEW);
    check("the game is held in reset during the download", `EMU.game_rst);
    @(posedge `FRAME.clk_rom);
    for( k=256; k<`TB_BYTES; k=k+1 ) begin
        #1;
        force `FRAME.hps_wr   = 1'b1;
        force `FRAME.hps_addr = load[k][8+:27];
        force `FRAME.hps_dout = load[k][7:0];
        @(posedge `FRAME.clk_rom); #1;
        force `FRAME.hps_wr   = 1'b0;
        n = 0; w_now = 0;
        while( n<7 ) begin
            @(posedge `FRAME.clk_rom);
            n = `FRAME.u_hps_io.ioctl_wait===1'b0 ? n+1 : 0;
            w_now = w_now+1;
            if( w_now>2000 ) begin $display("FAIL the download waits for ever"); $finish; end
        end
        if( w_now>maxwait ) maxwait = w_now;
    end
    release `FRAME.hps_wr; release `FRAME.hps_addr; release `FRAME.hps_dout;
    #2000 fio_end;
    #2000 check("the download ends", !`FRAME.hps_download && !`FRAME.ioctl_rom);
    bad = 0;
    for( k=0; k<`TB_BYTES; k=k+1 ) if( load[k][39] ) begin compare( load[k][8+:27]-HEAD, load[k][7:0] ); sent = sent+1; end
    $display("  ROM: %0d bytes, %0d writes, %0d wrong, a byte took %0d clocks at most", sent, writes-w0, bad, maxwait);
    check("ROM: every byte is in the SDRAM, each word written once", bad==0 && sent>1000 && writes-w0==sent/2);
    check("no word was lost in the loader's queue", `EMU.u_game.dwn_ovfl_cnt==0);
    check("the header chooses Escape Kids' board, two players", `EMU.u_game.u_game.esckids && `EMU.u_game.u_game.cabinet_2p &&
          !`EMU.u_game.u_game.simson && !`EMU.u_game.u_game.vendetta);
    end
    // the MRA's mod bytes (the second is the volume) and the DIP switches
    fio_set(8'd1);
    spi_w(IOVIEW|FIO, 16'h0054, r); spi_w(IOVIEW|FIO, 16'h0020, r); spi_w(IOVIEW|FIO, 16'h0061, r);
    wr(GPO, IOVIEW); fio_end;
    #1000 check("the mod bytes arrive", `FRAME.core_mod===7'h20 && `FRAME.game_vol===8'h61);
    fio_set(8'hFE);
    spi_w(IOVIEW|FIO, 16'h0054, r);
    spi_w(IOVIEW|FIO, 16'h0012, r); spi_w(IOVIEW|FIO, 16'h0034, r); spi_w(IOVIEW|FIO, 16'h0056, r); spi_w(IOVIEW|FIO, 16'h0078, r);
    wr(GPO, IOVIEW); fio_end;
    #1000 check("the DIP switches arrive", `EMU.dipsw===32'h78563412);

    for( k=0; k<4; k=k+1 ) bk[k] = 0;
    check("the host's reset holds the game", `EMU.game_rst===1'b1);
    status(0, 1'b0);
    #60000 check("the game left its reset", `EMU.game_rst===1'b0);
    $display("  the main CPU read its ROM %0d times in 60 us, at %h now", bk[0], `EMU.u_game.u_game.u_main.A);
    check("the main CPU runs the program at the reset vector", bk[0]>8 && `EMU.u_game.u_game.u_main.A[15:14]==2'b10 &&
                `EMU.u_game.u_game.u_main.berr_l===1'b0);
    if( !quick ) saves;

    // the menu and the pad
    status(10, 1'b1); #500 check("Service mode reaches dip_test", `EMU.dip_test===1'b0);
    status(10, 1'b0); #500 check("... and leaves it", `EMU.dip_test===1'b1);
    status(48, 1'b1); status(50, 1'b1);
    #500 check("CRT scale reaches jtframe_hsize and shows its factor", `FRAME.hsize_enable===1'b1 && `FRAME.hsize_scale===4'd2 &&
                `FRAME.status_menumask[2]===1'b0);
    status(50, 1'b0); status(48, 1'b0);
    #500 check("... off again", `FRAME.hsize_enable===1'b0 && `FRAME.status_menumask[2]===1'b1);
    joy(16'h0030); #2000 check("the pad's buttons, active low", `EMU.game_joy1[5:4]===2'b00 && `EMU.game_joy1[3:0]===4'hf);
    joy(16'h0000); #2000 check("... released", `EMU.game_joy1[5:4]===2'b11);
    joy(16'h0100); #2000 check("Coin", `EMU.game_coin[0]===1'b0);
    joy(16'h0000); #2000;
    joy(16'h0200); #2000 check("Service, the button after Coin", `EMU.game_service===1'b0);
    joy(16'h0400); #2000 check("Test, the next one", `EMU.dip_test===1'b0);
    joy(16'h0000); #2000 check("... released", `EMU.dip_test===1'b1 && `EMU.game_service===1'b1);
    joy(16'h0040); #2000 check("the third button: Auto Run", `EMU.game_joy1[6:4]===3'b011);
    joy(16'h0000); #2000;
    status(11, 1'b1); #500 check("Mute One-Two Voice reaches the sound", `EMU.u_game.u_game.u_sound.voice_mute===1'b1);
    status(11, 1'b0); #500 check("... off again", `EMU.u_game.u_game.u_sound.voice_mute===1'b0);

    // random tiles and colours, for the picture's whole path
    #0 $noise(dut.sys_top.emu.u_jtframe.u_game.u_game.u_video);
    timing;
    sprites;
    // the line counter goes to the last line of the picture: the blanking with the sprites' DMA, then the first lines
    @(posedge `EMU.hs) #100000;
    `CCU.u_vcnt.cnt = 9'h1ff-9'd6;
    for( k=0; k<4; k=k+1 ) bk[k] = 0;
    tab = `OBJ.u_scan.u_dma.gx_active_bank; dma_n=0; lvbl_n=0; vs_n=0; hs_n=0; de_n=0; rd0=reads;
    #(`TB_MS*1000000.0);
    $display("  %0d ms: reads of each bank %0d %0d %0d %0d; %0d HS, %0d DE lines, %0d pixels a line, %0d visible, %0d lines with a colour",
        `TB_MS, bk[0], bk[1], bk[2], bk[3], hs_n, de_n, px_line, px_dl, lit_n);
    check("a blanking with VS, then the first lines of a picture", lvbl_n==1 && vs_n==1 && hs_n>`TB_MS*13 && de_n>10 && de_n<=hs_n);
    check("the sprites' DMA ran and its table is in use", dma_n==1 && tab!==`OBJ.u_scan.u_dma.gx_active_bank);
    check("the picture's signals are known", ^{`EMU.VGA_DE, `EMU.VGA_HS, `EMU.VGA_VS, `EMU.VGA_R, `EMU.VGA_G, `EMU.VGA_B}!==1'bx && bad_x==0);
    $display("  %0d pixels a line reach the screen", crop_dl);
    check("384 pixels a line, 321 of the core's, 288 on the screen", px_line==384 && px_dl==321 && crop_dl==288);
    check("the CPUs, the tile maps and the sprites read the SDRAM", bk[0]>100 && bk[1]>0 && bk[2]>500 && bk[3]>100);
    check("the picture has colours", lit_n>10);
    $display("  SDRAM: %0d errors, %0d reads, %0d writes, %0d rows open for over 100 us", errors, reads, writes, long_acts);
    check("the SDRAM chip refuses nothing", errors==0);
    if( fails==0 ) $display("PASS escapekids_top"); else $display("FAIL escapekids_top: %0d", fails);
    $finish;
end

endmodule
`default_nettype wire
