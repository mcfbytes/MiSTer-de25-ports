// SPDX-License-Identifier: GPL-3.0-or-later
// The Saturn core's DDR clients (sat_ddr.sh): the same traffic through de25/rtl/ddram_a5.sv, or with UPSTREAM through
// rtl/ddram.sv. LAT is the board's measured mean from a command taken to the last of four words (172, 232 ns). With LL the
// port has sys/de25/ddr_ll.sv and a model of the controller (sat_ddr_ll.sv) instead. Data against a reference; times.
// DUAL: work RAM-H is on a second SDRAM bus, with UPSTREAM rtl/sdram2.sv, without de25/rtl/sdram2_a5.sv, whose module has
// every other client too (ddram_ds_a5.sv) but the CD ring; upstream's controller runs beside it and must be busy alike.
`timescale 1ps/1ps

// a memory port: words in order, the fourth LAT after its command in the mean, as ddrlat counts it on a board; up to OUT reads on their way; BUSY for CAL at the start
module sat_ddr_mem #(parameter integer LAT = 232000, OUT = 8, CAL = 0, BUSYPC = 0)
(
	input clk, input [28:0] ad, input [7:0] bl, input rd, we, input [63:0] di, input [7:0] be,
	output busy, output reg [63:0] q = 0, output reg v = 0
);
reg [63:0] mem [0:(1<<21)-1];
// {region, 256 KB window}
function [20:0] ix(input [28:0] a); ix = {a[23], a[20] | a[21], a[19:18], a[17] | a[21], a[16], a[14:0]}; endfunction
reg [63:0] snap [0:2047]; reg [7:0] qn [0:15]; time qt [0:15]; reg [3:0] wp = 0, rp = 0; integer n = 0, b = 0, k, sd = 5, sl = 9; reg stall = 0;
localparam integer T = 8791;   // 5 T below: the edge that sends, the next that takes, three words more
reg cal = 0; initial begin #(CAL + 1); cal = 1; end
assign busy = !cal || n >= OUT || stall;
integer cmds = 0;
always @(posedge clk) begin
	stall <= ($urandom(sd) % 100) < BUSYPC;
	v <= 0;
	if (!busy && (rd || we)) cmds = cmds + 1;
	if (!busy && we) for (k = 0; k < 8; k = k + 1) if (be[k]) mem[ix(ad)][8*k +: 8] = di[8*k +: 8];
	if (n > 0 && $time >= qt[rp]) begin
		v <= 1; q <= snap[{rp, b[6:0]}];
		if (b + 1 == qn[rp]) begin b = 0; rp = rp + 1; n = n - 1; end else b = b + 1;
	end
	// commands take effect in order: a read's words are those from before every later write
	if (!busy && rd) begin for (k = 0; k < bl; k = k + 1) snap[{wp, k[6:0]}] = mem[ix(ad + k)]; qn[wp] = bl; qt[wp] = $time + LAT - 5 * T + $urandom(sl) % T; wp = wp + 1; n = n + 1; end
end
endmodule

`ifdef DUAL
// upstream's rtl/sdram2.sv has a chip of its own that checks nothing: {row[10:0], column[7:0]} in bank 0
module sat_up2_chip(input clk, cs, ras_n, cas_n, we_n, input [12:0] a, inout [15:0] dq);
reg [15:0] m [0:(1<<19)-1]; reg [10:0] row = 0; reg [15:0] p1 = 16'hzzzz, p2 = 16'hzzzz, p3 = 16'hzzzz, w = 0; reg v = 0; reg set = 0;
assign dq = p3;
always @(posedge clk) begin
	p3 <= #6000 p2; p2 <= p1; p1 <= v ? w : 16'hzzzz; v <= 0;
	if (!cs) case ({ras_n, cas_n, we_n})
		3'b011: row <= a[10:0];
		3'b101: begin p1 <= m[{row, a[7:0]}]; w <= m[{row, a[7:0] ^ 8'd1}]; v <= 1; end
		3'b100: begin if (!a[11]) m[{row, a[7:0]}][7:0] <= dq[7:0]; if (!a[12]) m[{row, a[7:0]}][15:8] <= dq[15:8]; end
		default: ;
	endcase
end
endmodule
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout, output oe_out);
assign dataout = outclock ? datain_h : datain_l;
endmodule
`endif

module sat_ddr_tb;
`ifdef UPSTREAM
localparam UP = 1; parameter integer LAT = 172000, OUT = 8;
`else
localparam UP = 0; parameter integer LAT = 232000, OUT = 8;
`endif
parameter integer OPS = 3000, BUSYPC = 0, TR = 10, RT = 2200, NOTE = 0;
integer errs = 0, seed = 3, i;
task bad(input [8*32-1:0] s); begin errs = errs + 1; if (errs <= 15) $display("FAIL %0s at %0t", s, $time); end endtask
reg clk = 0, clk_sys = 0, run = 1, crun = 1; reg ph = 0; localparam real T = 8791.2;
always begin #(T/2.0); if (crun) begin clk = ~clk; if (clk) begin ph = ~ph; if (run || clk_sys) clk_sys = ph & run; end end end
reg rst = 0, quiesce = 0; wire parked;
reg h_rfs = 0, h_bst = 0, loose = 0, fh = 0;

reg [19:2] h_a = 0; reg [31:0] h_d = 0; reg h_rd = 0; reg [3:0] h_wr = 0; wire [31:0] h_q; wire h_b;
reg [18:1] c_a = 0; reg [15:0] c_d = 0; reg c_rd = 0; reg [1:0] c_wr = 0; wire [15:0] c_q; wire c_b;
reg [21:1] l_a = 0; reg [15:0] l_d = 0; reg l_rd = 0; reg [1:0] l_wr = 0; wire [15:0] l_q; wire l_b;
reg [18:1] v_a = 0; reg [15:0] v_d = 0; reg v_rd = 0; reg [1:0] v_wr = 0; reg [8:0] v_n = 0; wire [15:0] v_q; wire v_b;
reg [18:1] f_a = 0; reg [15:0] f_d = 0; reg f_rd = 0; reg [1:0] f_wr = 0; wire [15:0] f_q; wire f_b;
reg [13:1] r_a = 0; reg r_rd = 0; wire [15:0] r_q; wire r_b;
reg [25:1] k_a = 0; reg [15:0] k_d = 0; reg k_rd = 0; reg [1:0] k_wr = 0; wire [15:0] k_q; wire k_b;
reg [26:1] o_a = 0; reg [15:0] o_d = 0; reg [1:0] o_wr = 0; wire o_b;
reg [20:1] b_a = 0; reg [15:0] b_d = 0; reg b_rd = 0; reg [1:0] b_wr = 0; wire [15:0] b_q; wire b_b;

wire m1_b, m2_b, m1_v, m2_v, m1_rd, m2_rd, m1_we, m2_we; wire [28:0] m1_a, m2_a; wire [7:0] m1_n, m2_n, m1_e, m2_e; wire [63:0] m1_q, m2_q, m1_d, m2_d;
`ifdef DUAL
 `define RAMH .ramh_addr(18'd0), .ramh_dout(), .ramh_din(32'd0), .ramh_rd(1'b0), .ramh_wr(4'd0), .ramh_busy()
`else
 `define RAMH .ramh_addr(h_a), .ramh_dout(h_q), .ramh_din(h_d), .ramh_rd(h_rd), .ramh_wr(h_wr), .ramh_busy(h_b)
`endif
`define CL .clk(clk), .rst(rst), \
	`RAMH, \
	.cdram_addr(c_a), .cdram_dout(c_q), .cdram_din(c_d), .cdram_rd(c_rd), .cdram_wr(c_wr), .cdram_busy(c_b), \
	.raml_addr(l_a), .raml_dout(l_q), .raml_din(l_d), .raml_rd(l_rd), .raml_wr(l_wr), .raml_busy(l_b), \
	.vdp1vram_addr(v_a), .vdp1vram_dout(v_q), .vdp1vram_din(v_d), .vdp1vram_rd(v_rd), .vdp1vram_wr(v_wr), .vdp1vram_blen(v_n), .vdp1vram_busy(v_b), \
	.vdp1fb_addr(f_a), .vdp1fb_dout(f_q), .vdp1fb_din(f_d), .vdp1fb_rd(f_rd), .vdp1fb_wr(f_wr), .vdp1fb_busy(f_b), \
	.cdbuf_addr(r_a), .cdbuf_dout(r_q), .cdbuf_rd(r_rd), .cdbuf_busy(r_b), \
	.cart_addr(k_a), .cart_dout(k_q), .cart_din(k_d), .cart_rd(k_rd), .cart_wr(k_wr), .cart_busy(k_b), \
	.bios_addr(o_a), .bios_din(o_d), .bios_wr(o_wr), .bios_busy(o_b), \
	.bsram_addr(b_a), .bsram_dout(b_q), .bsram_din(b_d), .bsram_rd(b_rd), .bsram_wr(b_wr), .bsram_busy(b_b), \
	.DDRAM_CLK(), .DDRAM_BUSY(m1_b), .DDRAM_BURSTCNT(m1_n), .DDRAM_ADDR(m1_a), .DDRAM_DOUT(m1_q), .DDRAM_DOUT_READY(m1_v), .DDRAM_RD(m1_rd), \
	.DDRAM_DIN(m1_d), .DDRAM_BE(m1_e), .DDRAM_WE(m1_we)
`ifdef DUAL
 `define HA(x) {x[17], 1'b0, x}
 `define HHI(x) x[17], 1'b0
wire [31:0] u_q; wire u_b; wire [15:0] ud; wire [12:0] ua; wire [1:0] uba; wire ucs, uwe, uras, ucas, uck; reg sinit = 1;
reg [31:0] h_dr = 0; reg [3:0] h_wrr = 0; always @(posedge clk) begin h_dr <= h_d; h_wrr <= h_wr; end    // as Saturn.sv
up_sdram2 up2(.SDRAM_DQ(ud), .SDRAM_A(ua), .SDRAM_BA(uba), .SDRAM_nCS(ucs), .SDRAM_nWE(uwe), .SDRAM_nRAS(uras), .SDRAM_nCAS(ucas), .SDRAM_CLK(uck),
	.init(rst), .clk(clk), .addr(h_a), .din(h_dr), .wr(h_wrr), .rd(h_rd), .burst(h_bst), .dout(u_q), .rfs(h_rfs), .busy(u_b));
sat_up2_chip upc(.clk(uck), .cs(ucs), .ras_n(uras), .cas_n(ucas), .we_n(uwe), .a(ua), .dq(ud));
`else
 `define HA(x) {2'b00, x}
 `define HHI(x) 2'b00
`endif
`ifdef UPSTREAM
up_ddram dut(`CL);
assign parked = 1'b1;
 `ifdef DUAL
assign h_q = u_q, h_b = u_b;
 `endif
`elsif DUAL
wire [1:0] lo_free, lo_n, lo_be, lo_vp; wire lo_want, lo_go, lo_we, lo_v, lo_vlast; wire [23:1] lo_a; wire [15:0] lo_d; wire [4:0] lo_tag, lo_vtag; wire [31:0] lo_q;
wire p1_, p2_, ready, lost; assign parked = p1_ & p2_; reg en = 1; wire [31:0] dn_q; wire dn_b;
wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire nCS, nWE, nRAS, nCAS, SCLK;
wire late, stall; wire [2:0] why; wire [15:0] late_q;
`ifdef OLD_TEXT
wire [19:10] orow;                                           // up to 84e94e7: the row compare, and the write a clock early
`endif
sdram2 #(.TR(TR)) dut2(.SDRAM_DQ(DQ), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CLK(SCLK),
	.en(en), .init(rst), .clk(clk), .clk_sys(clk_sys), .quiesce(quiesce), .parked(p2_), .ready(ready), .lost(lost),
	.addr(h_a), .din(h_dr), .wr(h_wrr), .rd(h_rd), .burst(h_bst), .dout(h_q), .rfs(h_rfs), .busy(h_b),
`ifdef OLD_TEXT
	.wr_pre(|h_wr), .row(orow), .row_hit(orow == h_a[19:10]),
`endif
	.*);
ddram dut(`CL, .*, .quiesce(quiesce), .parked(p1_));
// the first longword at the clk_sys edge upstream's bypass serves, put together as rtl/SH/SH7604/BSC.sv does it
reg lt = 0, ll = 0; reg [31:0] lw, uw; integer nlate = 0;
always @(posedge clk_sys) begin
	lt = h_rd & dut2.first & dut2.st_num == 4'd9; ll = late; lw = h_q; uw = u_q;
	if (lt) begin nlate = nlate + 1; #1 if (!loose && !fh && {lw[31:16], ll ? late_q : lw[15:0]} !== uw) bad("RAM-H's first word is not upstream's in its earliest clock"); end
end
wire [15:0] q0, q1; wire e0, e1;   // NOTE: 1, 2 no module (pull-ups; the last word's charge), 3, 4, 5 a data line wrong low, high, in both bytes
`define CHIPP .BL(2), .RB(13), .CB(9), .T_AC(5400), .T_WR(15000), .T_RFC(60000), .WR_CK(0), .RT(RT)
// the pads as fitted: a command, an address and a written word leave 0.6 ns after the module's clock does
wire mCS, mWE, mRAS, mCAS; wire [1:0] mBA; wire [12:0] mA; wire [15:0] mDQ;
assign #600 {mCS, mWE, mRAS, mCAS, mBA, mA, mDQ} = {nCS, nWE, nRAS, nCAS, BA, A, DQ};
sat_sdram_model #(.CHIP(0), `CHIPP) c0(.clk(SCLK), .cs(mCS), .ras_n(mRAS), .cas_n(mCAS), .we_n(mWE), .ba(mBA), .a(mA), .dqm(mA[12:11]), .d(mDQ), .q(q0), .q_en(e0));
sat_sdram_model #(.CHIP(1), `CHIPP, .MW(1)) c1(.clk(SCLK), .cs(mCS), .ras_n(mRAS), .cas_n(mCAS), .we_n(mWE), .ba(mBA), .a(mA), .dqm(mA[12:11]), .d(mDQ), .q(q1), .q_en(e1));
wire [15:0] flaw = NOTE == 3 ? 16'h0008 : NOTE == 4 ? 16'h1000 : NOTE == 5 ? 16'h1008 : 16'h0000;
assign DQ = e0 & NOTE != 1 & NOTE != 2 ? q0 ^ flaw : 16'hzzzz, DQ = e1 & NOTE != 1 & NOTE != 2 ? q1 : 16'hzzzz;
assign (weak1, weak0) DQ = NOTE == 0 ? 16'hzzzz : NOTE == 2 ? 16'h7FFF : 16'hFFFF;
integer nhold = 0;
`ifdef OLD_TEXT
integer rgmax = 0, nmust = 0, ndue = 0, nmw = 0;
`else
// no refresh of RAM-H may wait longer than 6400 clocks: 1024 rows are 61.4 ms then at 106.75 MHz. A read may wait for a refresh
// that had to come (rf_must), not for any other
integer rgap = 0, rgmax = 0, nmust = 0, ndue = 0, nmw = 0, smust = 99;
wire rgo = dut2.hf_go & ~dut2.hr_e, rmust = rgo & ~dut2.rf_q & ~(dut2.rf_due & dut2.h_ar);
always @(posedge clk) begin
	smust <= rmust ? 0 : smust + (smust < 99); if (rmust) nmust <= nmust + 1; if (rgo & ~dut2.rf_q & ~rmust) ndue <= ndue + 1;
	if (dut2.rd_line & ~dut2.hr_e & smust < 8) begin fh <= 1; nmw <= nmw + 1; end else if (fh & ~dut2.hold & ~(h_b | u_b)) fh <= 0;
	if (!dut2.ready | quiesce) rgap <= 0; else if (rgo) begin rgap <= 0; if (rgap > rgmax) rgmax <= rgap; end else rgap <= rgap + 1;
	if (rgap == 6400) bad("RAM-H waits too long for a refresh");
end
always @(posedge clk) if (dut2.hold_go) nhold = nhold + 1;
`endif
always @(dut2.dq_oe, e0, e1) #1 if ((dut2.dq_oe && (e0 || e1)) || (e0 && e1)) bad("two drivers on the module's bus");
always @(negedge clk) if (ready && up2.init_done && !loose && !fh && h_b !== u_b) bad("RAM-H's wait is not upstream's");
// every row of the module that holds something, once in a refresh's round
reg seen [0:32767]; integer rows, ro; reg rseen = 0; initial for (ro = 0; ro < 32768; ro = ro + 1) seen[ro] = 0;
always @(posedge SCLK) if (!nCS && {nRAS, nCAS, nWE} == 3'b011) seen[{BA, A}] = 1;
`else
ddram dut(`CL, .quiesce(quiesce), .parked(parked), .DDRAM2_CLK(), .DDRAM2_BUSY(m2_b), .DDRAM2_BURSTCNT(m2_n), .DDRAM2_ADDR(m2_a), .DDRAM2_DOUT(m2_q),
	.DDRAM2_DOUT_READY(m2_v), .DDRAM2_RD(m2_rd), .DDRAM2_DIN(m2_d), .DDRAM2_BE(m2_e), .DDRAM2_WE(m2_we));
`endif
`ifndef DUAL
`ifndef UPSTREAM
`ifdef LL
sat_ddr_ll m2(.cclk(clk), .ad(m2_a), .bl(m2_n), .rd_i(m2_rd), .we(m2_we), .di(m2_d), .be(m2_e), .busy(m2_b), .q(m2_q), .v(m2_v));
`else
sat_ddr_mem #(.LAT(LAT), .OUT(OUT), .CAL(2000000), .BUSYPC(BUSYPC)) m2(.clk(clk), .ad(m2_a), .bl(m2_n), .rd(m2_rd), .we(m2_we), .di(m2_d), .be(m2_e), .busy(m2_b), .q(m2_q), .v(m2_v));
`endif
`endif
`endif
sat_ddr_mem #(.LAT(UP ? LAT : 410000), .OUT(8)) m1(.clk(clk), .ad(m1_a), .bl(m1_n), .rd(m1_rd), .we(m1_we), .di(m1_d), .be(m1_e), .busy(m1_b), .q(m1_q), .v(m1_v));

// the reference, by client; each knows its own region
reg [31:0] hm [0:65535]; reg [15:0] cm [0:131071], lm [0:131071], vm [0:131071], fm [0:131071], km [0:131071];
function [15:0] w16(input [63:0] w, input [1:0] a); w16 = w >> (16 * (3 - a)); endfunction

// ---- RAM-H: as the SCU and the SH-2 do. rd1: one word with its wait; brst: four words, the last three without one ----
task h_wait; begin
	@(posedge clk_sys); while (h_b) @(posedge clk_sys);     // sampled without a wait here
	@(posedge clk_sys);                                      // and the data taken here
end endtask
task h_burst(input [17:4] a, input [1:0] f); integer j; reg [1:0] w; begin
	for (j = 0; j < 4; j = j + 1) begin
		w = f + j; h_a <= {`HHI(a), a, w}; h_rd <= 1; @(posedge clk_sys);
		if (j == 0) h_wait; else @(posedge clk_sys);
		if (h_q !== hm[{a, w}]) bad("RAM-H burst data");
		h_rd <= 0; @(posedge clk_sys);
	end
end endtask
`ifdef DUAL
// rtl/sdram2.sv counts on four reads a request, as the SH-2 and the SCU make them
task h_read(input [17:2] a); h_burst(a[17:4], a[3:2]); endtask
`else
task h_read(input [17:2] a); begin
	h_a <= `HA(a); h_rd <= 1; @(posedge clk_sys); #1 ; h_wait; if (h_q !== hm[a]) bad("RAM-H data"); h_rd <= 0; @(posedge clk_sys);
end endtask
`endif
task h_write(input [17:2] a, input [31:0] d, input [3:0] e); integer j; begin
	h_a <= `HA(a); h_d <= d; h_wr <= e; for (j = 0; j < 4; j = j + 1) if (e[j]) hm[a][8*j +: 8] = d[8*j +: 8];
	@(posedge clk_sys); h_wait; h_wr <= 0; @(posedge clk_sys);
`ifdef DUAL
	repeat (3) @(posedge clk_sys);                           // 16 clocks from a write to what follows it; the 8 are h_tight's
`endif
end endtask
`ifdef DUAL
// what the SCU does on a second bus: writes every 8 clocks, a pause with two refreshes after the first in a new row; and a
// write or a read 8 clocks after a write in the other bank; and lines of eight longwords with `burst`
integer s9 = 29;
task h_ref; begin repeat (2) begin h_rfs <= 1; repeat (2) @(posedge clk_sys); h_rfs <= 0; repeat (2) @(posedge clk_sys); end end endtask
task h_put(input [17:2] a); integer j; reg [31:0] d; reg [3:0] e; begin
	d = $urandom(s9); e = $urandom(s9) % 3 ? 4'hF : $urandom(s9); h_a <= `HA(a); h_d <= d; h_wr <= e; for (j = 0; j < 4; j = j + 1) if (e[j]) hm[a][8*j +: 8] = d[8*j +: 8];
	repeat (2) @(posedge clk_sys); h_wr <= 0; repeat (2) @(posedge clk_sys);
end endtask
task h_dma(input [17:2] a, input integer n); integer j; begin
	for (j = 0; j < n; j = j + 1) begin h_put(a + j); if (((a + j) & 255) == 0) begin h_ref; repeat (2) @(posedge clk_sys); end end
	repeat (2) @(posedge clk_sys); h_ref; h_ref;
end endtask
task h_alt(input [17:2] a, input [17:2] b); begin h_put({1'b0, a[16:2]}); h_put({1'b1, b[16:2]}); h_put({1'b0, b[16:2]}); h_read({1'b1, a[16:2]}); repeat (2) @(posedge clk_sys); end endtask
// requests as close as rtl/SH/SH7604/BSC.sv makes them: after a write 8 clocks, or 16 if its flag for "same bank" is set, which
// is a request old: so a read, a write, a read follow each other in one bank after 8. Few lines, two rows a bank
reg h_fl = 0, h_pw = 0, h_pb = 0; reg [17:2] h_la = 0; integer tj, tk;    // h_la: the last write
task h_tight(input integer n); reg [17:2] a; reg [31:0] d; reg [3:0] e; reg isw; begin
	for (tj = 0; tj < n; tj = tj + 1) begin
		isw = $urandom(s9) % 100 < 55; a = $urandom(s9) & 16'h810F | 16'h0400;
		if (h_pw & h_fl) repeat (4) @(posedge clk_sys);
		else if ($urandom(s9) % 8 == 0) begin if (h_pw) repeat (4) @(posedge clk_sys); h_ref; h_pw = 0; end     // a pair of pulses, then 8 clocks from the second
		else if ($urandom(s9) % 8 == 0) begin if (h_pw) repeat (4) @(posedge clk_sys); h_eight(h_la[17:5]); h_pw = 0; end
		h_fl = h_pw & h_pb == a[17]; h_pw = isw; h_pb = a[17];
		if (isw) begin
			d = $urandom(s9); e = $urandom(s9) % 2 ? 4'hF : 4'd1 << ($urandom(s9) % 4) | $urandom(s9); h_a <= `HA(a); h_d <= d; h_wr <= e; h_la = a;
			for (tk = 0; tk < 4; tk = tk + 1) if (e[tk]) hm[a][8*tk +: 8] = d[8*tk +: 8];
			repeat (3) @(posedge clk_sys); h_wr <= 0; @(posedge clk_sys);
		end else h_burst(a[17:4], a[3:2]);
	end
	repeat (4) @(posedge clk_sys); h_pw = 0; h_fl = 0;
end endtask
// any even number of clocks from 8 on after a write or a refresh, as the machine never asks: the data and the chip's rules still hold
task h_loose(input integer n); reg [17:2] a; reg [31:0] d; reg [3:0] e; begin
	repeat (12) @(posedge clk_sys); loose = 1;
	for (tj = 0; tj < n; tj = tj + 1) begin
		a = $urandom(s9) & 16'h810F | 16'h0400;
		case ($urandom(s9) % 8)
			0, 1, 2, 3: begin
				d = $urandom(s9); e = $urandom(s9) % 2 ? 4'hF : $urandom(s9) | 4'd1; h_a <= `HA(a); h_d <= d; h_wr <= e; h_la = a;
				for (tk = 0; tk < 4; tk = tk + 1) if (e[tk]) hm[a][8*tk +: 8] = d[8*tk +: 8];
				repeat (3) @(posedge clk_sys); h_wr <= 0; @(posedge clk_sys);
			end
			4: if ($urandom(s9) % 2) h_eight(h_la[17:5]); else begin h_rfs <= 1; repeat (2) @(posedge clk_sys); h_rfs <= 0; repeat (2) @(posedge clk_sys); end
			default: h_burst(a[17:4], a[3:2]);
		endcase
		if ($urandom(s9) % 2) repeat ($urandom(s9) % 6) @(posedge clk_sys);
	end
	repeat (24) @(posedge clk_sys); loose = 0;
end endtask
task h_eight(input [17:5] a); integer j; reg [2:0] w; begin
	h_bst <= 1;
	for (j = 0; j < 8; j = j + 1) begin
		w = j; h_a <= {`HHI(a), a, w}; h_rd <= 1; @(posedge clk_sys);
		if (j == 0) h_wait; else @(posedge clk_sys);
		if (h_q !== hm[{a, w}]) bad("RAM-H data, a burst of eight");
		h_rd <= 0; if (j == 3) h_bst <= 0; @(posedge clk_sys);
	end
	repeat (4) @(posedge clk_sys);
end endtask
`endif
// ---- the 16-bit clients: rd held until not busy, the data taken on that edge ----
`define RD16(NAME, P, W, R, TXT) \
task NAME``_read(input [17:1] a); begin P``a <= W; P``rd <= 1; repeat (2) @(posedge clk_sys); while (P``b) @(posedge clk_sys); \
	if (P``q !== R) bad(TXT); P``rd <= 0; @(posedge clk_sys); end endtask
`define WR16(NAME, P, W, R) \
task NAME``_write(input [17:1] a, input [15:0] d, input [1:0] e); begin P``a <= W; P``d <= d; P``wr <= e; if (e[0]) R[7:0] = d[7:0]; if (e[1]) R[15:8] = d[15:8]; \
	repeat (2) @(posedge clk_sys); while (P``b) @(posedge clk_sys); P``wr <= 0; @(posedge clk_sys); end endtask
`RD16(c, c_, {1'b0, a}, cm[a], "CD RAM data")
`WR16(c, c_, {1'b0, a}, cm[a])
`RD16(l, l_, {4'b0100, a}, lm[a], "RAM-L data")
`WR16(l, l_, {4'b0100, a}, lm[a])
`RD16(k, k_, {8'd0, a}, km[a], "cartridge data")
`WR16(k, k_, {8'd0, a}, km[a])
`RD16(f, f_, {1'b0, a}, fm[a], "framebuffer data")
`WR16(f, f_, {1'b0, a}, fm[a])
// ---- VDP1: a sprite line is a burst asked for with its first word, then each word by itself ----
task v_get(input [17:1] a, input [8:0] n, input chk); begin
	v_a <= {1'b0, a}; v_n <= n; v_rd <= 1; @(posedge clk_sys); v_rd <= 0; @(posedge clk_sys); while (v_b) @(posedge clk_sys);
	if (chk && !UP && v_q !== vm[a]) bad("VDP1 VRAM data"); @(posedge clk_sys); while (v_b) @(posedge clk_sys);
end endtask
task v_put(input [17:1] a, input [15:0] d, input [1:0] e); begin
	v_a <= {1'b0, a}; v_d <= d; v_wr <= e; v_n <= 0; if (e[0]) vm[a][7:0] = d[7:0]; if (e[1]) vm[a][15:8] = d[15:8];
	@(posedge clk_sys); v_wr <= 0; @(posedge clk_sys); while (v_b) @(posedge clk_sys);
end endtask
task v_line(input [17:1] a, input [8:0] n, input rev); integer j; begin
	v_get(a, n, 0); for (j = 0; j < n; j = j + 1) v_get(rev ? a + n - 1 - j : a + j, 0, 1);
end endtask

// ---- the workloads: mean time of one operation ----
real t0; reg stop = 0; integer hn, cn, ln, vn; real hs, cs, ls, vs;
task quiet; begin repeat (400) @(posedge clk_sys); end endtask
task report(input [8*40-1:0] s, input real sum, input integer n); $display("TIME %0s | %0.1f", s, sum / n / 1000.0); endtask
`define TIMED(TXT, N, BODY) t0 = $realtime; for (i = 0; i < N; i = i + 1) begin BODY end report(TXT, $realtime - t0, N); quiet;
reg [17:4] ha; reg [17:1] va, a16; integer kk; reg all_c = 0;

// everything at once: each client its own mix
integer s1 = 21, s2 = 22, s3 = 23, s4 = 24, s5 = 25, s6 = 26, j1, j2, j3, j4, j5, j6, j7, busyh = 0;
integer sw, sd, jl; reg [17:4] p1; reg [17:1] p2, p3, p4, p5, p6;
task mix(input integer n); begin
	hs = 0; cs = 0; ls = 0; vs = 0; hn = 0; cn = 0; ln = 0; vn = 0;
	fork
		begin p1 = $urandom(s1); for (j1 = 0; j1 < n; j1 = j1 + 1) begin
			t0 = $realtime;
			case ($urandom(s1) % 9)
				0: h_write($urandom(s1), $urandom(s1), 4'hF);
				1: h_write({p1, 2'b00} + ($urandom(s1) % 12), $urandom(s1), $urandom(s1));
				2: begin p1 = $urandom(s1); if ($urandom(s1) % 2) p1 = p1 & 14'h03FF; h_burst(p1, $urandom(s1)); end
				3: h_read($urandom(s1) & 16'h1FFF);
`ifdef DUAL
				4: h_dma($urandom(s1), 1 + $urandom(s1) % 80);
				5: h_alt($urandom(s1), $urandom(s1));
				6: h_eight($urandom(s1));
				7: h_tight(1 + $urandom(s1) % 24);
 `ifdef OLD_TEXT
				8: h_tight(1 + $urandom(s1) % 24);                               // the machine's own spacing must show the fault
 `else
				8: begin h_loose(1 + $urandom(s1) % 24); t0 = $realtime; end      // no request of the machine: not in the time
 `endif
`endif
				default: begin p1 = p1 + 1; h_burst(p1, 2'd0); end
			endcase
			hs = hs + $realtime - t0; hn = hn + 1; repeat ($urandom(s1) % 6) @(posedge clk_sys);
		end end
		begin p2 = 0; for (j2 = 0; j2 < n; j2 = j2 + 1) begin
			if ($urandom(s2) % 4 == 0) p2 = $urandom(s2); else p2 = p2 + 1;
			if ($urandom(s2) % 4 == 0) c_write($urandom(s2) % 2 ? p2 + $urandom(s2) % 24 : p2, $urandom(s2), 1 + $urandom(s2) % 3); else c_read(p2);
			repeat ($urandom(s2) % 8) @(posedge clk_sys);
		end end
		begin p3 = 0; for (j3 = 0; j3 < n; j3 = j3 + 1) begin
			if ($urandom(s3) % 5 == 0) p3 = $urandom(s3); else p3 = p3 + 1;
			if ($urandom(s3) % 4 == 0) l_write(p3 + $urandom(s3) % 24, $urandom(s3), 1 + $urandom(s3) % 3); else l_read(p3);
			repeat ($urandom(s3) % 8) @(posedge clk_sys);
		end end
		begin for (j4 = 0; j4 < n / 12 + 1; j4 = j4 + 1) begin
			p4 = $urandom(s4); v_line(p4, 1 + $urandom(s4) % 70, $urandom(s4) % 2);
			if ($urandom(s4) % 2) begin v_put(p4 + $urandom(s4) % 20, $urandom(s4), 3); v_put(p4 + $urandom(s4) % 20, $urandom(s4), 1); end
			// a sprite, upwards or flipped, with writes into it from time to time
			sw = 2 * (1 + $urandom(s4) % 16); sd = $urandom(s4) % 2; p4 = $urandom(s4) & 17'h1FFFC;
			for (jl = 0; jl < 8; jl = jl + 1) begin
				if ($urandom(s4) % 6 == 0) v_put(sd ? p4 - jl * sw + $urandom(s4) % sw : p4 + jl * sw + $urandom(s4) % sw, $urandom(s4), 3);
				if ($urandom(s4) % 9 == 0) v_get($urandom(s4), 0, 1);
				v_line(sd ? p4 - jl * sw : p4 + jl * sw, sw, sd);
			end
			// a request off the burst while it still comes, and one word alone
			v_get(p4, 1 + $urandom(s4) % 64, 1); v_get($urandom(s4), 0, 1); v_get(p4 + $urandom(s4) % 40, 0, 1);
		end end
		begin for (j5 = 0; j5 < n / 2; j5 = j5 + 1) begin
			p5 = $urandom(s5) & 17'h1FF; if ($urandom(s5) % 2) f_write(p5, $urandom(s5), 3); else f_read(p5);
			repeat ($urandom(s5) % 30) @(posedge clk_sys);
		end end
		begin p6 = 0; for (j6 = 0; j6 < n; j6 = j6 + 1) begin
			if ($urandom(s6) % 4 == 0) p6 = $urandom(s6); else p6 = p6 + 1;
			if ($urandom(s6) % 5 == 0) k_write(p6 + $urandom(s6) % 24, $urandom(s6), 1 + $urandom(s6) % 3); else k_read(p6);
			repeat ($urandom(s6) % 20) @(posedge clk_sys);
		end end
		begin for (j7 = 0; j7 < n / 4; j7 = j7 + 1) begin
			r_a <= j7 * 3; r_rd <= 1; repeat (2) @(posedge clk_sys); while (r_b) @(posedge clk_sys);
			if (r_q !== w16({4{16'h0}} | m1.mem[{1'b0, 1'b1, 4'b0010, 15'd0} + ((j7 * 3) >> 2)], (j7 * 3) & 3)) bad("CD ring data");
			r_rd <= 0; repeat (1 + j7 % 40) @(posedge clk_sys);
		end end
	join
end endtask

// the module's place of a 16-bit word: {bank, row, column} of address [23:1]
function [23:0] LO(input [22:0] a); LO = {1'b1, a[3], a[22:10], a[9:4], a[2:0]}; endfunction

integer q;
initial begin
	for (i = 0; i < 65536; i = i + 1) hm[i] = i * 32'h9E3779B1; for (i = 0; i < 131072; i = i + 1) begin cm[i] = i * 40503; lm[i] = i * 30011; vm[i] = i * 21011; fm[i] = i * 9001; km[i] = i * 50021; end
	#1;
`ifdef UPSTREAM
 `define M m1
 `define B 21'h080000
`elsif DUAL
 `define M m1
 `define B 21'h000000
`else
 `define M m2
 `define B 21'h000000
`endif
	// region index {ad[23], ad[20], ad[19:16]}: RAM-L 0x100000 2, RAM-H 0x300000 6, VRAM 0x400000 8, FB 0x480000 9, CD 0x800000 0x10, cart 0x4000000 0x20
	for (i = 0; i < 32768; i = i + 1) begin
		`M.mem[{6'h06, i[14:0]}] = {hm[2*i], hm[2*i+1]};
		`M.mem[{6'h02, i[14:0]}] = {lm[4*i], lm[4*i+1], lm[4*i+2], lm[4*i+3]}; `M.mem[{6'h08, i[14:0]}] = {vm[4*i], vm[4*i+1], vm[4*i+2], vm[4*i+3]};
		`M.mem[{6'h09, i[14:0]}] = {fm[4*i], fm[4*i+1], fm[4*i+2], fm[4*i+3]}; `M.mem[{6'h10, i[14:0]}] = {cm[4*i], cm[4*i+1], cm[4*i+2], cm[4*i+3]};
		`M.mem[{6'h20, i[14:0]}] = {km[4*i], km[4*i+1], km[4*i+2], km[4*i+3]}; m1.mem[{6'h12, i[14:0]}] = i * 64'h9E3779B97F4A7C15;
	end
`ifdef DUAL
	for (i = 0; i < 65536; i = i + 1) begin
		{upc.m[{i[15], 1'b0, i[15:0], 1'b0}], upc.m[{i[15], 1'b0, i[15:0], 1'b1}]} = hm[i];
 `ifndef UPSTREAM
		{c0.mem[{1'b0, i[15], 5'd0, i[15:8], i[7:0], 1'b0}], c0.mem[{1'b0, i[15], 5'd0, i[15:8], i[7:0], 1'b1}]} = hm[i];
 `endif
	end
 `ifndef UPSTREAM
	for (i = 0; i < 131072; i = i + 1) begin
		c0.mem[LO({6'b000100, i[16:0]})] = lm[i]; c0.mem[LO({6'b000110, i[16:0]})] = cm[i]; c0.mem[LO({6'b001100, i[16:0]})] = vm[i];
		c0.mem[LO({6'b001110, i[16:0]})] = fm[i]; c0.mem[LO({6'b100000, i[16:0]})] = km[i];
	end
 `endif
`endif
	repeat (4) @(posedge clk_sys); rst <= 1; repeat (40) @(posedge clk_sys); rst <= 0; repeat (200) @(posedge clk_sys);
`ifdef DUAL
 `ifndef UPSTREAM
	wait (ready); #1;
	if (NOTE != 0) begin
		if (lost && (why[2] ? {1'b0, why[1:0]} : 3'd0) == (NOTE < 3 ? 0 : NOTE - 2)) $display("PASS note %0d: why %b", NOTE, why); else $display("FAIL note %0d: lost %b why %b", NOTE, lost, why);
		$finish(0); #1;
	end
	if (lost || why !== 3'b100) begin bad("the module's test"); $display("NOTE why %b", why); end repeat (20) @(posedge clk_sys);
 `endif
`endif
	// the first 4 KB are a RAM of their own, unwritten so far
	for (i = 0; i < 1024; i = i + 1) h_write(i, $urandom(seed), 4'hF);
	quiet;
	`TIMED("RAM-H, a stream of 16-byte bursts", OPS / 4, h_burst(1024 + i, 0); repeat (4) @(posedge clk_sys);)
	`TIMED("RAM-H, a stream of longwords", OPS, h_read(8192 + i);)
	`TIMED("RAM-H, bursts at random", OPS / 4, h_burst($urandom(seed) | 14'h0400, i);)
	`TIMED("RAM-H, a loop over 8 KB, bursts", OPS / 2, h_burst(2048 + i % 512, 0);)
	`TIMED("RAM-H, a loop over 32 KB, bursts", OPS / 2, h_burst(4096 + i % 2048, 0);)
	`TIMED("RAM-H, a copy, longwords", OPS / 2, h_read(16384 + i); h_write(32768 + i, $urandom(seed), 4'hF);)
	`TIMED("RAM-H, three streams in turn", OPS / 2, h_read(20480 + 1024 * 13 * (i % 3) + i / 3);)
	`TIMED("RAM-L, a stream of words", OPS, l_read(i);)
	`TIMED("RAM-L, words at random", OPS / 4, l_read($urandom(seed));)
	`TIMED("CD RAM, a stream of words", OPS, c_read(i);)
	`TIMED("cartridge, a stream of words", OPS, k_read(i);)
	`TIMED("VDP1, a line of 16 pixels in 16 colours", OPS / 8, v_line(i * 4, 4, 0);)
	`TIMED("VDP1, a line of 64 pixels in 16 colours", OPS / 8, v_line(i * 16, 16, 0);)
	`TIMED("VDP1, a line of 64 pixels in 256 colours", OPS / 16, v_line(i * 32, 32, 0);)
	`TIMED("VDP1, a line of 64 pixels in RGB, flipped", OPS / 16, v_line(i * 64, 64, 1);)
	`TIMED("VDP1, a line of 16 pixels in RGB, flipped", OPS / 16, v_line(i * 16, 16, 1);)
	`TIMED("VDP1, a line of 320 pixels in RGB", OPS / 32, v_line(i * 320, 320, 0);)
	`TIMED("VDP1, words at random", OPS / 4, v_get($urandom(seed), 0, 1);)
	`TIMED("VDP1, 32 words written in a row", OPS / 16, for (kk = 0; kk < 32; kk = kk + 1) v_put(32768 + i * 32 + kk, i + kk, 3);)
	`TIMED("framebuffer rest, 32 words written in a row", OPS / 16, for (kk = 0; kk < 32; kk = kk + 1) f_write(i * 32 + kk, i + kk, 3);)
	`TIMED("framebuffer rest, words at random", OPS / 4, f_read($urandom(seed) | 17'h10000);)
	`TIMED("RAM-L, writes at random", OPS / 4, l_write($urandom(seed), i, 3);)
	`TIMED("CD RAM, words at random", OPS / 4, c_read($urandom(seed));)
	`TIMED("cartridge, words at random", OPS / 4, k_read($urandom(seed));)
	`TIMED("VDP1, a command's 16 words", OPS / 8, for (kk = 0; kk < 16; kk = kk + 1) v_get(65536 + i * 16 + kk, 0, 1);)
	// the clients that show in the frame rate, all at once
	t0 = 0; mix(OPS);
	report("RAM-H in the mix", hs, hn);
	vs = 0; ls = 0; cs = 0;
	fork
		begin stop = 0; for (j1 = 0; !stop; j1 = j1 + 1) begin h_burst(($urandom(s1) % 4 == 0 ? $urandom(s1) : 5000 + j1) | 14'h0400, 0); repeat (4) @(posedge clk_sys); end end
		begin for (j4 = 0; j4 < OPS / 8; j4 = j4 + 1) begin hs = $realtime; v_line(j4 * 16, 16, 0); vs = vs + $realtime - hs; end stop = 1; end
	join
	h_rd <= 0; quiet; report("VDP1, 64 pixels in 16 colours, RAM-H busy", vs, OPS / 8);
`ifndef UPSTREAM
	// the clock switch: the machine stops anywhere, the block parks, its clock stops, all goes on
	fork
		mix(OPS / 2);
		begin for (q = 0; q < 40; q = q + 1) begin
			#(1000000 + $urandom(seed) % 3000000); @(negedge clk); run = 0; #200000 quiesce = 1; wait (parked); 
`ifdef DUAL
			if (c0.open_[0] | c0.open_[1] | c0.open_[2] | c0.open_[3] | (|dut2.rp_v)) bad("parked with a bank open");
`else
			if (dut.o_n != 0) bad("parked with a read on its way");
`endif

			@(negedge clk); crun = 0; #300000; crun = 1; #100000 quiesce = 0; #300000 run = 1;
		end end
	join
	// a reset with reads on their way
	for (q = 0; q < 40; q = q + 1) begin
		h_a <= $urandom(seed) | 18'h400; h_rd <= 1; c_a <= $urandom(seed); c_rd <= 1; l_a <= $urandom(seed); l_rd <= 1; v_a <= $urandom(seed); v_n <= 60; v_rd <= 1; k_a <= $urandom(seed); k_rd <= 1;
		repeat ($urandom(seed) % 40) @(posedge clk_sys); {h_rd, c_rd, l_rd, v_rd, k_rd} <= 0; rst <= 1; repeat (2) @(posedge clk_sys); rst <= 0; repeat (1 + $urandom(seed) % 12) @(posedge clk_sys);
`ifdef DUAL
		repeat (300) @(posedge clk_sys);          // the machine's own reset is longer
 `ifndef UPSTREAM
		wait (ready); repeat (2) @(posedge clk_sys);
 `endif
`endif
		fork h_burst($urandom(seed) | 14'h0400, 0); c_read($urandom(seed)); l_read($urandom(seed)); v_line($urandom(s4), 40, 0); k_read($urandom(seed)); join
	end
	mix(OPS / 4);
	// a save file loaded under a line that is held
	l_a <= 21'h080000; l_rd <= 1; repeat (60) @(posedge clk_sys); l_rd <= 0; @(posedge clk_sys);
	b_a <= 20'h00000; b_d <= 16'hBEEF; b_wr <= 3; repeat (2) @(posedge clk_sys); while (b_b) @(posedge clk_sys); b_wr <= 0; repeat (8) @(posedge clk_sys);
	l_rd <= 1; repeat (2) @(posedge clk_sys); while (l_b) @(posedge clk_sys); if (l_q !== 16'hBEEF) bad("a stale line after a save was loaded"); l_rd <= 0;
	@(posedge clk_sys) b_rd <= 1; repeat (2) @(posedge clk_sys); while (b_b) @(posedge clk_sys); if (b_q !== 16'hBEEF) bad("backup RAM data"); b_rd <= 0;
	// the upload channel
	for (q = 0; q < 64; q = q + 1) begin o_a <= 26'h2000100 + q; o_d <= q * 777; o_wr <= 3; repeat (2) @(posedge clk_sys); while (o_b) @(posedge clk_sys); o_wr <= 0; @(posedge clk_sys); km[17'h100 + q] = q * 777; end
	repeat (8) @(posedge clk_sys); for (q = 0; q < 64; q = q + 1) k_read(17'h100 + q);
`endif
`ifdef DUAL
 `ifndef UPSTREAM
	// every row that holds something is opened in a round of the refresh
	for (i = 0; i < 32768; i = i + 1) seen[i] = 0;
	for (i = 0; i < 1024; i = i + 1) begin h_ref; repeat (3) @(posedge clk_sys); end
	repeat (6300 << TR) @(posedge clk); rows = 0;
	for (i = 0; i < 32768; i = i + 1) if (seen[i]) rows = rows + 1;
	for (i = 0; i < 512; i = i + 1) if (!seen[i] || !seen[8192 + i]) bad("a row of RAM-H without a refresh");
	for (i = 0; i < 8192; i = i + 1) if ((i < 2048 || i >= 4096) && (!seen[16384 + i] || !seen[24576 + i])) bad("a row without a refresh");
	if (nlate < 100) bad("RAM-H's first words were hardly compared");
	if (nhold < OPS / 50 + 1) bad("hardly a read had to wait for its bank");
	$display("MODULE | %0d rows refreshed, chip errors %0d %0d, chip 2 commands %0d (10 an initialisation), %0d reads waited for their bank; RAM-H's longest gap between refreshes %0d clocks, %0d behind a read, %0d that had to come, %0d reads waited for one", rows, c0.errors, c1.errors, c1.used, nhold, rgmax, ndue, nmust, nmw);
	errs = errs + c0.errors + c1.errors; if (c1.used != 10 * c1.mrs) bad("chip 2 is used");
	// switched off: the machine's reset, at once and for good
	en = 0; repeat (8) @(posedge clk); if ({SCLK, A, BA, nCS, nRAS, nCAS, nWE, DQ} !== 36'bZ) bad("a pin driven with the switch down"); if (!lost) bad("switched off and not seen"); en = 1; repeat (3000) @(posedge clk); if (!lost) bad("the switch brought lost contents back");
 `endif
`endif
	quiet;
	if (errs == 0) $display("PASS %0s", UP ? "upstream" : "sat_ddr"); else $display("FAIL %0d errors", errs);
	$finish(0);
end
parameter integer STOP = 0;            // a planted fault: the first error is enough, as some leave a client waiting for ever
`ifndef UPSTREAM
`ifdef DUAL
always @(errs, c0.errors, c1.errors) if (STOP != 0 && errs + c0.errors + c1.errors != 0) begin $display("stopped at the first error"); $finish(0); end
`endif
`endif
initial begin #400000000000; $display("FAIL the bench did not end"); $finish(0); end
endmodule
