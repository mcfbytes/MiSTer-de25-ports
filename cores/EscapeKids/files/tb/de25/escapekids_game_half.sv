/* SPDX-License-Identifier: GPL-3.0-or-later */

// The game (jtsimson_game_sdram), the SDRAM controller and the strict chip. escapekids_game.py builds it twice: with this
// board's texts, and as the DE10's with every module named gold_*
`timescale 1ns/1ps
module half(
    input             clk, clk_sd, clk24, clk96, rst, pxl2_cen, pxl_cen,
    input      [ 6:0] joy,
    output     [23:0] rgb,
    output     [ 3:0] sync,
    output     [31:0] snd,
    output     [24:0] cpu,      // write, address, data
    output     [91:0] rq        // the four banks' requests
);

wire [21:0] a0, a1, a2, a3;
wire [ 3:0] rd, bwr, dst, dok, rdy, ack;
wire [15:0] dout, din0, din1, din2, din3, prog_data;
wire [ 1:0] dsn0, dsn1, dsn2, dsn3, prog_mask, prog_ba;
wire [21:0] prog_addr;
wire        prog_we, prog_rd, prog_rdy, prog_ack, prog_dst, prog_dok, init, sample;
wire [15:0] sdq;
wire [12:0] sa;
wire [ 1:0] sba;
wire        dqml, dqmh, nwe, ncas, nras, ncs, cke;
wire [ 7:0] red, green, blue;
wire [15:0] left, right;
wire        lhbl, lvbl, hs, vs, game_rst = rst | init;

assign rgb  = { red, green, blue };
assign sync = { lhbl, lvbl, hs, vs };
assign snd  = { left, right };
assign rq   = { rd, a0, a1, a2, a3 };
assign cpu  = { u_game.u_game.cpu_we, u_game.u_game.cpu_addr, u_game.u_game.cpu_dout };

jtsimson_game_sdram u_game(
    .rst(game_rst), .clk(clk), .rst24(game_rst), .clk24(clk24), .rst48(game_rst), .clk48(clk), .rst96(game_rst), .clk96(clk96),
    .pxl2_cen(pxl2_cen), .pxl_cen(pxl_cen),
    .red(red), .green(green), .blue(blue), .LHBL(lhbl), .LVBL(lvbl), .HS(hs), .VS(vs),
    .cab_1p(4'hf), .coin(4'hf), .joystick1(joy), .joystick2(7'h7f), .joystick3(7'h7f), .joystick4(7'h7f),
    .dial_x(2'd0), .dial_y(2'd0),
    .joyana_l1(16'd0), .joyana_l2(16'd0), .joyana_l3(16'd0), .joyana_l4(16'd0),
    .joyana_r1(16'd0), .joyana_r2(16'd0), .joyana_r3(16'd0), .joyana_r4(16'd0),
    .snd_en(6'h3f), .snd_vol(8'h80), .status(32'd0), .dipsw(32'hffffffff),
    .dip_pause(1'b1), .dip_test(1'b1), .service(1'b1), .tilt(1'b1), .dip_flip(), .dip_fxlevel(2'd0),
    .gfx_en(4'hf), .debug_bus(8'd0), .debug_view(),
    .ioctl_addr(26'd0), .ioctl_dout(8'd0), .ioctl_wr(1'b0), .ioctl_rom(1'b0), .ioctl_ram(1'b0), .ioctl_cart(1'b0),
    .ioctl_din(), .dwnld_busy(), .data_read(dout),
    .ba0_addr(a0), .ba1_addr(a1), .ba2_addr(a2), .ba3_addr(a3), .ba_rd(rd), .ba_wr(bwr),
    .ba_dst(dst), .ba_dok(dok), .ba_rdy(rdy), .ba_ack(ack),
    .ba0_din(din0), .ba1_din(din1), .ba2_din(din2), .ba3_din(din3), .ba0_dsn(dsn0), .ba1_dsn(dsn1), .ba2_dsn(dsn2), .ba3_dsn(dsn3),
    .prog_data(prog_data), .prog_rdy(prog_rdy), .prog_ack(prog_ack), .prog_dst(prog_dst), .prog_dok(prog_dok),
    .prog_ba(prog_ba), .prog_we(prog_we), .prog_rd(prog_rd), .prog_mask(prog_mask), .prog_addr(prog_addr),
    .snd_left(left), .snd_right(right), .snd_vu(), .snd_peak(), .sample(sample)
);

jtframe_board_sdram #(.SDRAMW(23),.MISTER(1)) u_ctl(
    .rst(rst), .clk(clk),
`ifdef MISTER_DE25
    .clk_dq(clk_sd),
`endif
    .lhbl(lhbl), .init(init), .prog_en(1'b0),
    .ba0_addr({1'b0,a0}), .ba1_addr({1'b0,a1}), .ba2_addr({1'b0,a2}), .ba3_addr({1'b0,a3}),
    .burst_addr(23'd0), .burst_ba(2'd0), .burst_rd(1'b0), .burst_wr(1'b0), .burst_din(16'd0),
    .burst_ack(), .burst_rdy(), .burst_dst(), .burst_dok(),
    .ba_rd(rd), .ba_wr(bwr), .ba0_din(din0), .ba0_dsn(dsn0), .ba1_din(din1), .ba1_dsn(dsn1),
    .ba2_din(din2), .ba2_dsn(dsn2), .ba3_din(din3), .ba3_dsn(dsn3),
    .ba_ack(ack), .ba_rdy(rdy), .ba_dst(dst), .ba_dok(dok), .dout(dout),
    .prog_addr({1'b0,prog_addr}), .prog_data(prog_data), .prog_dsn(prog_mask), .prog_ba(prog_ba),
    .prog_we(prog_we), .prog_rd(prog_rd), .prog_dok(prog_dok), .prog_rdy(prog_rdy), .prog_dst(prog_dst), .prog_ack(prog_ack),
    .sdram_dq(sdq), .sdram_a(sa), .sdram_dqml(dqml), .sdram_dqmh(dqmh), .sdram_nwe(nwe), .sdram_ncas(ncas),
    .sdram_nras(nras), .sdram_ncs(ncs), .sdram_ba(sba), .sdram_cke(cke)
);

// the pads, as in escapekids_top_tb.sv. Nothing writes to the chip here
reg         ck_p=0, cke_p=0;
reg  [ 3:0] cm_p=4'hf;
reg  [16:0] ad_p=0;
integer     errors, reads, writes, acts, refreshes, long_acts;
always @(clk_sd) ck_p <= #1.5 clk_sd;
always @* begin cm_p <= #2 { ncs, nras, ncas, nwe }; ad_p <= #2 { sba, dqmh, dqml, sa }; cke_p <= #2 cke; end
sdram_strict #(.ROWS_SIM(9),.ROWS_ALL(1)) u_chip(
    .clk(ck_p), .cke(cke_p), .ncs(cm_p[3]), .nras(cm_p[2]), .ncas(cm_p[1]), .nwe(cm_p[0]),
    .a(ad_p[12:0]), .ba(ad_p[16:15]), .dqm(ad_p[14:13]), .dq(sdq), .fpga_oe(1'b0),
    .errors(errors), .reads(reads), .writes(writes), .acts(acts), .refreshes(refreshes), .long_acts(long_acts)
);
endmodule
