// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/md_ram_a5.sv against the DE10's altsyncram settings as models (rtl/bram.vhd: NEW_DATA_NO_NBE_READ on a port's
// own write, the other port's write in that clock undefined; rtl/SVP/mlab.vhd), random traffic; X where the DE10 has X.
`timescale 1ns/1ps
module ref_ram #(parameter AWA = 8, DWA = 8, AWB = 8, DWB = 8) (     // altsyncram BIDIR_DUAL_PORT, one or two clocks
	input clka, clkb, input [AWA-1:0] aa, input [DWA-1:0] da, input [DWA/8-1:0] ba, input wa, output reg [DWA-1:0] qa,
	input [AWB-1:0] ab, input [DWB-1:0] db, input [DWB/8-1:0] bb, input wb, output reg [DWB-1:0] qb);
reg [7:0] m [0:(1<<AWA)*DWA/8-1];
integer i;
initial begin for (i = 0; i < (1<<AWA)*DWA/8; i = i + 1) m[i] = 0; qa = 0; qb = 0; end
localparam NA = DWA/8, NB = DWB/8;
// byte addresses; a byte the other port writes on the same clock reads X (DONT_CARE)
always @(posedge clka) for (i = 0; i < NA; i = i + 1) begin
	qa[i*8 +: 8] <= wa ? (ba[i] ? da[i*8 +: 8] : 8'hxx) : (wb && (aa*NA+i)/NB == ab && bb[(aa*NA+i)%NB]) ? 8'hxx : m[aa*NA+i];
	if (wa && ba[i]) m[aa*NA+i] <= da[i*8 +: 8];
end
integer j;
always @(posedge clkb) for (j = 0; j < NB; j = j + 1) begin
	qb[j*8 +: 8] <= wb ? (bb[j] ? db[j*8 +: 8] : 8'hxx) : (wa && (ab*NB+j)/NA == aa && ba[(ab*NB+j)%NA]) ? 8'hxx : m[ab*NB+j];
	if (wb && bb[j]) m[ab*NB+j] <= db[j*8 +: 8];
end
endmodule

module md_ram_tb;
parameter integer N = 60000;
integer seed = 5, bad = 0, checks = 0, n = 0;
reg clk = 0, wclk = 0;
initial forever #5 clk = ~clk;
initial forever #7 wclk = ~wclk;
reg [31:0] r0, r1, r2, r3; reg [255:0] r256;
always @(negedge clk) begin r0 = $random(seed); r1 = $random(seed); r2 = $random(seed); r3 = $random(seed);
	r256 = {$random(seed), $random(seed), $random(seed), $random(seed), $random(seed), $random(seed), $random(seed), $random(seed)}; n = n + 1; end
// few addresses, so that ports meet
wire [4:0] xa = {r0[18], r0[3:0]}, xb = {r1[18], r1[3:0]};
wire wa = r0[20], wb = r1[20] & r1[21];
// two writers never write one byte on one clock (undefined on both boards)
wire clash = (xa[4:1] == xb[4:1]) || (xa == xb);
function same(input [15:0] q, input [15:0] e); integer k; begin same = 1; for (k = 0; k < 16; k = k + 1) if (e[k] !== 1'bx && q[k] !== e[k]) same = 0; end endfunction
task chk(input ok, input [8*8-1:0] who, input [15:0] q, input [15:0] e); begin checks = checks + 1; if (!ok) begin bad = bad + 1; if (bad < 8) $display("FAIL %0s: %h, want %h at %0t", who, q, e, $time); end end endtask

// the save RAM: a byte port and a word port (dpram_dif 17,8,16,16)
wire [15:0] sq, sqb, seb; wire [7:0] se; wire swb = wb & ~(wa & clash);
md_a5_lanes #(.AW(16), .WIDE_A(0)) sav(.clk(clk), .addr_a({12'd0, xa}), .d_a({2{r2[7:0]}}), .be_a(2'b11), .we_a(wa), .q_a(sq), .addr_b({11'd0, xb}), .d_b(r3[15:0]), .we_b(swb), .q_b(sqb));
ref_ram #(17, 8, 16, 16) sar(.clka(clk), .clkb(clk), .aa({12'd0, xa}), .da(r2[7:0]), .ba(1'b1), .wa(wa), .qa(se), .ab({11'd0, xb}), .db(r3[15:0]), .bb(2'b11), .wb(swb), .qb(seb));
// the 68000's RAM (dpram 15,16) with byte enables
wire [15:0] cq, cqb, ce, ceb;
md_a5_lanes #(.AW(15), .WIDE_A(1)) cpu(.clk(clk), .addr_a({10'd0, xa}), .d_a(r2[15:0]), .be_a(r0[23:22]), .we_a(wa), .q_a(cq), .addr_b({10'd0, xb}), .d_b(r3[15:0]), .we_b(swb), .q_b(cqb));
ref_ram #(15, 16, 15, 16) cpr(.clka(clk), .clkb(clk), .aa({10'd0, xa}), .da(r2[15:0]), .ba(r0[23:22]), .wa(wa), .qa(ce), .ab({10'd0, xb}), .db(r3[15:0]), .bb(2'b11), .wb(swb), .qb(ceb));
// the Z80's RAM (dpram 13,8)
wire [7:0] zq, zqb, ze, zeb;
md_a5_tdp #(.AW(13), .DW(8)) z80(.clk(clk), .addr_a({8'd0, xa}), .d_a(r2[7:0]), .we_a(wa), .q_a(zq), .addr_b({8'd0, xb}), .d_b(r3[7:0]), .we_b(swb), .q_b(zqb));
ref_ram #(13, 8, 13, 8) z8r(.clka(clk), .clkb(clk), .aa({8'd0, xa}), .da(r2[7:0]), .ba(1'b1), .wa(wa), .qa(ze), .ab({8'd0, xb}), .db(r3[7:0]), .bb(1'b1), .wb(swb), .qb(zeb));
// the SVP's program RAM (spram 10,16)
wire [15:0] iq, ie;
md_a5_sp #(.AW(10), .DW(16)) irm(.clk(clk), .addr({5'd0, xa}), .d(r2[15:0]), .we(wa), .q(iq));
ref_ram #(10, 16, 10, 16) irr(.clka(clk), .clkb(clk), .aa({5'd0, xa}), .da(r2[15:0]), .ba(2'b11), .wa(wa), .qa(ie), .ab(10'd0), .db(16'd0), .bb(2'b00), .wb(1'b0), .qb());
// the VRAM (spram 8,256), checked where no write was on the clock before
wire [255:0] vq; reg [255:0] vm [0:255]; reg [255:0] ve; reg vw = 1; integer i;
initial for (i = 0; i < 256; i = i + 1) vm[i] = 0;
md_a5_vram vrm(.clk(clk), .addr({3'd0, xa}), .d(r256), .be(32'd1 << r3[4:0]), .we(wa), .q(vq));
always @(posedge clk) begin vw <= wa; ve <= vm[xa]; if (wa) vm[xa][r3[4:0]*8 +: 8] <= r256[r3[4:0]*8 +: 8]; end
// the SVP's pointer RAMs: written on the clock, read at once
wire [15:0] mq; reg [15:0] mm [0:255];
initial for (i = 0; i < 256; i = i + 1) mm[i] = 0;
md_a5_mlab #(.AW(8), .DW(16)) mla(.clk(clk), .we(wa), .d(r2[15:0]), .wa({3'd0, xa}), .ra({3'd0, xb}), .q(mq));
always @(posedge clk) if (wa) mm[xa] <= r2[15:0];
// the TMSS ROM: loaded on one clock, read on the other afterwards
reg [9:0] tw = 0, tr = 0; reg tl = 0; wire [15:0] tq; reg [9:0] trq = 0;
md_a5_sdp2 #(.AW(10), .DW(16)) tms(.wclk(wclk), .waddr(tw), .d({tw[5:0], tw}), .we(~tl), .rclk(clk), .raddr(tr), .q(tq));
always @(posedge wclk) if (!tl) begin tw <= tw + 1; if (&tw) tl <= 1; end
always @(posedge clk) begin tr <= tr + 7; trq <= tr; end

// the SMS boot ROM: every byte against rtl/mboot.mif (md_ram.sh writes its text to mif.hex)
reg [7:0] bm [0:16383]; reg [13:0] ba = 0, baq = 0; wire [7:0] bq; integer nb = 0;
initial begin #1 $readmemh("mif.hex", bm); end
md_a5_mboot bot(.clk(clk), .addr(ba), .q(bq));
always @(posedge clk) begin ba <= ba + 1; baq <= ba; end

always @(negedge clk) #1 if (n > 4) begin       // the next address is up already: a read must be the registered one
	chk(same(sq, {2{se}}) && sq[7:0] === sq[15:8], "save A", sq, se); chk(same(sqb, seb), "save B", sqb, seb);
	chk(same(cq, ce), "68k A", cq, ce); chk(same(cqb, ceb), "68k B", cqb, ceb);
	chk(same(zq, ze), "z80 A", zq, ze); chk(same(zqb, zeb), "z80 B", zqb, zeb);
	chk(same(iq, ie), "IRAM", iq, ie);
	if (!vw) chk(vq === ve, "VRAM", vq[15:0], ve[15:0]);
	chk(mq === mm[xb], "MLAB", mq, mm[xb]);
	chk(bq === bm[baq] && ^bm[baq] !== 1'bx, "BOOT", bq, bm[baq]); nb = nb + 1;
	if (tl && n > 2000) chk(tq === {trq[5:0], trq}, "TMSS", tq, {trq[5:0], trq});
	if (n > N) begin
		if (bad == 0 && checks > 8 * N && nb > 16384) $display("PASS md_ram: %0d checks", checks); else $display("FAILED md_ram: %0d of %0d", bad, checks);
		$finish;
	end
end
endmodule
