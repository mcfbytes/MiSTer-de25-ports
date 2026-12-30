// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/tumble_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, the strict SDRAM chip and small programs
// of our own for each family of boards. Built with MISTER_DE25 and without it: the signatures must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module tumble_pll(input wire refclk, rst, output wire outclk_0, outclk_1, outclk_2, outclk_3, outclk_4, outclk_5, locked);
de25_pll_core p(.refclk(refclk), .rst(1'b0), .outclk_0(outclk_0), .outclk_1(outclk_1), .locked(locked));
assign outclk_2 = outclk_0, outclk_3 = 0, outclk_4 = outclk_0, outclk_5 = 0;       // nothing reads what runs on them
endmodule
`endif
// 48 MHz twice, the second at the phase of de25/core_mhz (the DE10's is the same). LOCK: the clock at which the PLL locks; the DE10
// text lacks the two flops on the lock, so its PLL locks later here, and both machines start on the same clock
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, output reg locked);
localparam integer H = 10416;
integer n = 0;
initial begin outclk_0 = 0; locked = 0; forever begin #H outclk_0 = 1; n = n + 1; locked = n >= `LOCK; #H outclk_0 = 0; end end
initial begin outclk_1 = 0; #(H + `PHASE); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
endmodule

module tumble_emu_tb;
localparam integer FULL = 'h880010, SHORT = 'h8010;
int SIZE = SHORT;                          // the loaded part of the image; the sound and PIC programs are put into the chip by hand
int unsigned ROT = 0, FRAMES = 8, BAD = 0, CFG = 1;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1, osd = 0; initial begin #400000 rst = 0; end
wire [12:0] A; wire [1:0] BA; wire ML, MH, CS, WE, RAS, CAS, CK, CKE; wire [15:0] DQ, dqo; wire dqoe;
wire vclk, hs, vs, de, cep, fben, dclk, dwe; wire [7:0] r, g, b, dbe; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi; reg dbusy = 0, dready = 0; wire drd; reg [63:0] ddo = 0;
wire [383:0] bus; wire [31:0] fbase; wire [11:0] fw, fh; wire [13:0] fst; wire [4:0] ffm; wire fbl, led; reg vbl = 0;
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(1'b0), .PLL_REFRST(1'b0),
`endif
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(osd), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_BASE(fbase), .FB_WIDTH(fw), .FB_HEIGHT(fh), .FB_STRIDE(fst), .FB_FORCE_BLANK(fbl), .FB_FORMAT(ffm), .FB_VBL(vbl), .FB_LL(1'b0), .LED_USER(led), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(ddo), .DDRAM_DOUT_READY(dready), .DDRAM_WE(dwe), .DDRAM_RD(drd),
	.SDRAM_CLK(CK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_nCS(CS), .SDRAM_nCAS(CAS),
	.SDRAM_nRAS(RAS), .SDRAM_nWE(WE));
wire ctl_oe = emu.u_sdram.u_sdram.dq_oe;          // the DE10 build has this net from tumble_emu.sh's copy
integer c_err, c_rd, c_wr, c_act, c_ref, c_long; wire [15:0] dqc;
// the chip's data come back 3 ns after they leave it
assign dqc = ctl_oe ? DQ : 16'hzzzz;
reg [15:0] dqr = 0; always @(dqc) dqr <= #3000 dqc;
assign DQ = ctl_oe ? 16'hzzzz : dqr;
tumble_sdram_strict #(.ROWS_ALL(1)) chip(.clk(CK), .cke(CKE), .ncs(CS), .nras(RAS), .ncas(CAS), .nwe(WE), .ba(BA), .a(A), .dqm({MH, ML}), .dq(dqc), .fpga_oe(ctl_oe),
	.errors(c_err), .reads(c_rd), .writes(c_wr), .acts(c_act), .refreshes(c_ref), .long_acts(c_long));
function automatic [23:0] place(input [1:0] b, input [21:0] w); place = {b, w[20:9] ^ {3'd0, w[21], 8'd0}, w[21], w[8:0]}; endfunction

// ---- the link: the download player's frames, and the status words straight on the bus
wire clk = emu.clk48;
reg w_v = 0, w_head = 0; reg [31:0] w_d = 0; wire a_go, own, hold, strobe; wire [3:0] sel; wire [15:0] din;
reg io_en = 0, io_st = 0, fp_en = 0; reg [15:0] io_d = 0;
hps_ocram_fplay #(.GAP(`GAP)) player(.clk_sys(clk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37]), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));
assign bus[31:16] = own ? din : io_d;
assign bus[33] = own ? strobe : io_st;
assign bus[34] = own ? sel[0] : io_en;
assign bus[35] = own ? sel[1] : fp_en;
assign bus[45:38] = 0;
assign bus[94:46] = 0;
int unsigned wrong = 0, waits = 0;
wire [127:0] OPT = 128'(ROT) << 1;                              // Rotate screen: 0 as it is, 1 and 2 turned, 3 = 180
task automatic fail(input string s); wrong++; if (wrong < 12) $display("FAIL %s at %0t", s, $time); endtask
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 90000000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] dat [0:257];
task automatic frame(input int n);
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (int j = 0; j < n; j += 2) entry(0, {(j + 1 < n) ? dat[j+1] : 16'd0, dat[j]});
endtask
reg [7:0] img [0:FULL-1], save_ [0:162]; reg [7:0] file [0:FULL-1];
task automatic load(input [7:0] ix, input int size); int n;
	dat[0] = 16'h55; dat[1] = {8'd0, ix}; frame(2);
	dat[0] = 16'h53; dat[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;                                   // 16-bit words: this core's hps_io takes a byte from each
		dat[0] = 16'h54; for (int i = 0; i < n; i++) dat[i+1] = {8'd0, file[p+i]};
		frame(n + 1);
	end
	dat[0] = 16'h53; dat[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
task automatic status(input [127:0] v);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i < 9; i++) begin io_d <= (i == 0) ? 16'h1e : v[(i-1)*16 +: 16]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask

task automatic fp(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); while (bus[37]) @(posedge clk); repeat (2) @(posedge clk); endtask
task automatic save(input [7:0] ix, input int size);                                     // the save file read back into got
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); fp(16'h55); fp({8'd0, ix}); fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h53); fp(16'h00AA); fp_en <= 0; repeat (6) @(posedge clk); while (bus[37]) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h54);
	for (int i = 0; i < size; i++) begin fp(16'h0); got[i] = bus[7:0]; end
	fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h53); fp(16'h0000); fp_en <= 0; repeat (6) @(posedge clk);
endtask
reg [7:0] got [0:255];

// ---- the running machine, signed on every clk_sys from the moment the ROM is in
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, wsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0, colours = 0, shaded = 0, wn = 0, vn = 0, pcm = 0, pmc = 0; reg vs_q = 0, de_q = 0, go = 0;
reg [23:0] rgb_q = 0; reg [7:0] buf_q = 0; reg whole = 0;
`define G emu.u_game.u_game
wire [319:0] now = {`G.cpu_addr, `G.cpu_dout, `G.read_mux, `G.ASn, `G.UDSn, `G.LDSn, `G.cpu_rnw, `G.irq_pending, `G.main_addr, `G.main_ok, `G.snd_addr, `G.snd_cs, `G.snd_ok,
	`G.scr2_addr, `G.scr2_ok, `G.scr3_addr, `G.scr3_ok, `G.objrom_addr, `G.objrom_ok, `G.oki_din, `G.oki_write, `G.oki_rom_addr, `G.oki_rom_ok, `G.sound_latch,
	`G.funky_pic_pc, emu.ba_rd, emu.ba_ack, emu.ba_rdy, emu.data_read, `G.opm_cs_n, `G.opm_wr_n, `G.semicom_ym_dout};
wire [63:0] now2 = {emu.red, emu.green, emu.blue, emu.pxl_cen, emu.HS, emu.VS, emu.LHBL, emu.LVBL, `G.pf1_pixel, `G.pf2_pixel, `G.object_pixel, 4'd0};
wire [63:0] masked = {dbe[7] ? ddi[63:32] : 32'd0, dbe[0] ? ddi[31:0] : 32'd0};
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2} ^ {now[255:192] << 3} ^ {now[319:256] << 4}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ now2 ^ {4'd0, r, g, b, hs, vs, de, cep, 32'd0}) * 64'h100000001b3 + (vsig >> 47);     // the game's picture and the core's outputs
	if (al != 0) loud <= loud + 1;
	if (`G.oki_write) pcm <= pcm + 1;
	if (!`G.opm_cs_n && !`G.opm_wr_n) pmc <= pmc + 1;
	if (`G.object_opaque && emu.pxl_cen) shaded <= shaded + 1;
	if (runclk % 100000 == 99999) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
	if (fr > 0 && runclk % 800000 == 0) $display("FB %0d %b %h %0d %0d %0d %0d %b", runclk, fben, fbase, fw, fh, fst, ffm, fbl);
	// the framebuffer's words in their order, not their clocks, from the first whole frame (a change of buffer): the two builds
	// begin the half frame before it, black, a word or two apart
	if (dwe && !dbusy) begin buf_q <= dad[28:21]; if (buf_q != 0 && buf_q != dad[28:21]) whole <= 1; end
	if (dwe && !dbusy && (whole || buf_q != 0 && buf_q != dad[28:21])) begin
		wsig <= (wsig ^ {dad, dbe, 27'd0} ^ masked) * 64'h100000001b3 + (wsig >> 47); wn <= wn + 1;
		if (wn % 5000 == 4999) $display("WR %0d %h", wn, wsig);
	end
end
always @(posedge clk) if (emu.rst48 || !go) begin vn <= 0; vbl <= 0; end else begin vn <= (vn == 799999) ? 0 : vn + 1; vbl <= vn < 30000; end      // the HDMI side: 60 Hz
always @(posedge clk) if (bus[37]) waits <= waits + 1;
always @(posedge vclk) if (cep && go) begin
	vs_q <= vs; de_q <= de; rgb_q <= {r, g, b};
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) nonblack <= nonblack + 1; if ({r, g, b} != rgb_q) colours <= colours + 1; end
	if (de && !de_q) lines <= lines + 1;
	if (vs && !vs_q) begin
		fr <= fr + 1;
		$display("PIC frame %0d: %0d lines, %0d pixels, %0d not black, %0d changes, %0d of sprites, %0d DDR writes", fr, lines, pix, nonblack, colours, shaded, ndd);
		if (fr > 1 && (lines != 241 || pix != 241 * 321)) fail("the picture's size");
		if (fr > 3 && (nonblack < 20000 || colours < 10000)) fail("the picture is empty");
		if (fr > 4 && BAD == 0 && shaded == 0) fail("no sprite in the picture");
		if (fr > 5 && ndd != (ROT == 0 ? 0 : 241 * 321)) fail("the framebuffer's writes");
		if (fr > 8 && (fben != (ROT != 0) || fbl)) fail("the framebuffer's enable");
		pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0; colours <= 0; shaded <= 0;
	end
end
// the DDR takes a write in 72 ns and more, the same in both builds
reg [7:0] dn = 0;
`ifdef MISTER_DE25
always @(posedge clk) dbusy <= dn[1:0] == 0;                             // the DE10's screen_rotate does not look at BUSY: its port is never busy here
`endif
always @(posedge clk) begin dn <= dn + 8'd1; if (dwe && !dbusy && go) ndd <= ndd + 1; end
function automatic [15:0] ram(input [14:0] at); ram = {`G.u_work_ram.u_hi.mem[at], `G.u_work_ram.u_lo.mem[at]}; endfunction
function automatic [7:0] score(input int i); int a; a = i < 160 ? 'h3C10 + i : 'h3C01 + i - 160; score = a[0] ? ram(15'(a >> 1)) : ram(15'(a >> 1)) >> 8; endfunction

// ---- the made-up ROM: noise, and small programs
int pc;
task automatic w(input [15:0] v); img[pc+16] = v[15:8]; img[pc+17] = v[7:0]; pc += 2; endtask
task automatic l(input [31:0] v); w(v[31:16]); w(v[15:0]); endtask
task automatic a(input [15:0] op, input [31:0] v); w(op); l(v); endtask                                             // op and a long
task automatic mw(input [15:0] v, input [31:0] to); w(16'h33FC); w(v); l(to); endtask                                // move.w #v,to
task automatic br(input [15:0] op, input int to); w(op); w(16'(to - pc)); endtask                                    // bra.w, dbra
int base [0:7], mask [0:7], nr; int WORK, CTRL, CMD;
task automatic area(input int b, input int bytes); base[nr] = b; mask[nr] = bytes - 2; nr++; endtask
task automatic map_();
	nr = 0; WORK = 'h120000; CTRL = 'h300000; CMD = 'h100000;
	case (CFG)
		'h10: begin WORK = 'hFF0000; area('h140000, 'h1000); area('h160000, 'h800); area('h320000, 'h2000); area('h322000, 'h2000); CMD = 'h100004; end
		'h20, 'h22: begin area('h140000, 'h800); area('h160000, 'h1000); area('h320000, 'h2000); area('h322000, 'h1000); area('h1A0000, 'h1000); area('h341000, 'h2000); end
		'h30: begin WORK = 'hF00000; CTRL = 'hA00000; CMD = 'hEC0000; area('hCF0000, 'h400); area('h700000, 'h1000); area('hA20000, 'h1000); area('hA22000, 'h1000); end
		'h40: begin WORK = 'h140000; CMD = 'h1D010A; area('h120000, 'h800); area('h160000, 'h800); area('h320000, 'h1000); area('h322000, 'h1000); area('h200000, 'h800);
			area('h340000, 'h800); area('h242000, 'h800); end
		default: begin area('h140000, 'h800); area('h160000, 'h800); area('h320000, 'h1000); area('h322000, 'h1000); area('h1A0000, 'h800); end
	endcase
endtask
task automatic program_; int t;
	map_();
	pc = 0; l(WORK + 'h3000); l(32'h400); for (int i = 2; i < 64; i++) l(i == 30 ? 32'h300 : 32'h340);
	pc = 'h300; a(16'h52B9, WORK + 'h2010); w(16'h4E73);                                                             // level 6: the picture's
	pc = 'h340; a(16'h52B9, WORK + 'h2020); w(16'h4E73);                                                             // any other: none may come
	pc = 'h400; w(16'h46FC); w(16'h2700); a(16'h203C, 32'h3A7C5E11); a(16'h263C, 32'h00010203); a(16'h2A3C, 0); a(16'h283C, 0);
	for (int i = 0; i < nr; i++) begin a(16'h41F9, base[i]); w(16'h323C); w(16'((mask[i] + 2) / 4 - 1)); t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); br(16'h51C9, t); end
	a(16'h41F9, WORK + 'h2000); w(16'h323C); w(16'h000F); w(16'h7000); t = pc; w(16'h20C0); br(16'h51C9, t);         // the counters: 0
	if (CFG == 1) begin mw(16'h0000, WORK + 'h3C00); mw(16'h0000, WORK + 'h3C02); mw(16'h0050, WORK + 'h3CAE); mw(16'h4400, WORK + 'h3C10); end   // the bytes that the core waits for, last
	mw(16'h0000, CTRL); mw(16'h0013, CTRL + 2); mw(16'h0021, CTRL + 4); mw(16'h0105, CTRL + 6); mw(16'h0040, CTRL + 8); mw(16'h0080, CTRL + 12);
	w(16'h46FC); w(16'h2000);
	t = pc; a(16'h52B9, WORK + 'h2000);
	a(16'h0684, 32'h1236); a(16'h0284, 32'h07FFE); w(16'h2244); w(16'hD651);                                         // a word of the ROM
	a(16'h0685, 32'h2346); a(16'h0285, 32'h01FFE); w(16'h2045); a(16'hD1FC, WORK); w(16'h3083); w(16'hD650); w(16'h1143); w(16'h0001); w(16'hD650);
	for (int i = 0; i < nr; i++) begin
		a(16'h0685, 32'h1346 + i * 'h122); w(16'h2005); a(16'h0280, mask[i]); w(16'h2040); a(16'hD1FC, base[i]);
		w(16'h3083); w(16'hD650); w(16'h1083); w(16'hD650);                                                          // a word and a byte there and back
	end
	a(16'h33C3, CTRL + 2); a(16'h33C3, CTRL + 8); a(16'hD679, 32'h180000); a(16'hD679, 32'h180002); a(16'hD679, 32'h180008);
	if (CFG == 'h40) begin a(16'hD679, 32'h1D000C); a(16'hD679, 32'h1D0382); a(16'h33C3, CMD); end
	if (CFG == 'h30) begin a(16'hD679, 32'hE00000); a(16'hD679, 32'hE40000); a(16'h33C3, 32'hE00000); a(16'h33C3, 32'hEE0000); a(16'h33C3, CMD); end
	if (CFG == 5) a(16'h33C3, CMD);
	if (CFG == 'h20 || CFG == 'h22) begin a(16'h33C3, CMD); a(16'h33C3, 32'h100002); end
	if (CFG == 'h10) begin                                                                                           // the YM2151 from the 68000: a register a turn
		w(16'h3C03); w(16'h0246); w(16'h00FF); a(16'h33C6, 32'h100000); w(16'h4E71); w(16'h4E71); w(16'h1C03); a(16'h33C6, 32'h100002); a(16'hD679, 32'h100002);
	end
	if (CFG <= 2 || CFG == 'h10) begin                                                                               // the MSM6295 (or the PIC before it): now and then a phrase
		a(16'h3C39, WORK + 'h2002); w(16'h0246); w(16'h001F); w(16'h6600); w(16'h0022);
		a(16'h3C39, WORK + 'h2002); w(16'hEA4E); w(16'h0246); w(16'h003F); w(16'h0046); w(CFG == 2 ? 16'h0000 : 16'h0080); a(16'h33C6, CMD); w(CFG == 2 ? 16'h4E71 : 16'h3C3C); w(CFG == 2 ? 16'h4E71 : 16'h0021); a(16'h33C6, CMD);
	end
	br(16'h6000, t);
endtask
// a byte of an 8-bit slot of bank 0, or a program word, straight into the chip (the first byte of a pair is the low lane of a sound word)
task automatic poke(input [21:0] at, input [15:0] v); chip.mem[place(2'd0, at)] = v; chip.mv[place(2'd0, at)] = 1; endtask
reg [7:0] z [0:255];
task automatic sound_; int n; reg [2047:0] c;
	for (int i = 0; i < 256; i++) z[i] = 0;
	// Z80, a turn: the latch and its RAM there and back, a YM2151 register (SemiCom), now and then a phrase of the MSM6295, the sample bank, a pause
	n = 75; c = 2048'hF33100D82100D006003A08F0A877AE80777E237CE607F6D067783200F00000ED5FAE3201F078E61F200C780FF6813202F03E213202F078E603320EF03A01F03A02F00E500D20FD04C30900;
	if (CFG == 5) begin n = 121; c = 2048'hF3310088ED56C348000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000F53A00A0321080F1FBED4D00000000000600212080FB3A00A0A877AE807778E61F200C780FF6813200983E2132009878E6033200903A00980E500D20FD04C34E00; end
	for (int i = 0; i < n; i++) z[i] = c[8 * (n - 1 - i) +: 8];
	for (int i = 0; i < 128; i++) poke(22'('h80000 + i), {z[2*i+1], z[2*i]});
	// PIC16C57: OKI phrases from port B with a strobe on port C, the latch taken and acknowledged; no-operations, and a jump back
	if (CFG == 'h40) for (int i = 0; i < 2048; i++) begin automatic reg [11:0] p = 12'h000;
		case (i % 128) 0: p = 12'hC80 | 12'((i / 128) + 1); 1, 6: p = 12'h026; 2, 7: p = 12'hC31; 3, 8, 11, 13, 15: p = 12'h027; 4: p = 12'hC21; 5: p = 12'hC21; 10: p = 12'hC2F; 12: p = 12'hC1F; 14: p = 12'hC3F;
			16: p = 12'hC05; 17: p = 12'h025; default: p = 12'h000; endcase
		if (i == 2047) p = 12'hA00;
		poke(22'('hA0000 + i), {p[7:0], 4'd0, p[11:8]});
	end
endtask

initial begin int k, n; reg [31:0] x; reg [7:0] was_;
	void'($value$plusargs("rot=%d", ROT)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD)); void'($value$plusargs("cfg=%h", CFG));
	if ($test$plusargs("full")) SIZE = FULL;
	x = 32'h1234567; for (int i = 0; i < FULL; i++) begin x ^= x << 13; x ^= x >> 17; x ^= x << 5; img[i] = x[7:0]; end
	for (int i = 0; i < 16; i++) img[i] = 0;
	{img[0], img[1], img[2], img[3], img[4], img[5]} = 48'h544D424C0100 | 48'(CFG); img[6] = 8'd1; img[10] = 8'h08; img[13] = 8'h10; img[15] = 8'd1;
	program_();
	while (emu.rst_sd !== 1'b0 || $time < 1000000) @(posedge clk);
	while (emu.sdram_init) @(posedge clk);
	$display("TIME initialized at %0d", $time);
	repeat (5000) @(posedge clk);
	status(128'd1 | OPT);                                                     // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	for (int i = 0; i < SIZE; i++) file[i] = img[i];
	if (BAD != 0) file[BAD] = ~file[BAD];
	load(8'd0, SIZE);
	k = 0; while (emu.dwnld_busy && k < 1000) begin @(posedge clk); k++; end
	repeat (200) @(posedge clk);
	if (emu.core_profile != CFG[7:0] || `G.config_id != CFG[7:0] || `G.tile_len_bytes != 24'h080000 || `G.sprite_len_bytes != 24'h100000) fail("the image's header");
`ifdef MISTER_DE25
	if (BAD == 0) for (int i = 16; i < SIZE && i < 'h100010; i += 2) if (chip.mem[place(2'd0, 22'((i - 16) >> 1))] !== {img[i], img[i+1]}) fail("a word of the program in the SDRAM");
`endif
	x = 32'h811c9dc5; n = 0;
	for (int i = 0; i < (1 << 24); i++) if (chip.mv[i] === 1'b1) begin x = (x ^ {16'd0, chip.mem[i]} ^ {8'd0, 24'(i)}) * 32'h01000193; n++; end
	$display("SIG image %0d words %h", n, x);
`ifdef MISTER_DE25
	if (n != (SIZE - 16) / 2) fail("words missing in the SDRAM");
`else
	k = 0;                                                                    // a word that the DE10 text lost is counted and put right
	for (int i = 16; i < SIZE && i < 'h100010; i += 2) if (chip.mem[place(2'd0, 22'((i - 16) >> 1))] !== {img[i], img[i+1]}) begin k++; poke(22'((i - 16) >> 1), {img[i], img[i+1]}); end
	$display("LOST %0d words of the program in the load", k);
`endif
	sound_();
	file[0] = CFG[7:0]; load(8'd1, 1);
	file[0] = 8'hFF; file[1] = 8'hFE; load(8'd254, 2);
	if (CFG == 1) begin
		// the released file's places of the scores, with short waits: the real ones last seconds
		{file[0], file[1], file[2], file[3], file[4], file[5], file[6], file[7]} = 64'h000007D0_00FF0004;
		{file[8], file[9], file[10], file[11], file[12], file[13], file[14], file[15]} = 64'h00040001_00080F00;
		{file[16], file[17], file[18], file[19], file[20], file[21], file[22], file[23]} = 64'h00123C10_00A04450;
		{file[24], file[25], file[26], file[27], file[28], file[29], file[30], file[31]} = 64'h00123C01_00030000;
		load(8'd3, 32);
		for (int i = 0; i < 163; i++) begin save_[i] = 8'(i * 7 + 3); file[i] = save_[i]; end
		load(8'd4, 163);
	end
	go = 1;
	status(OPT);
	while (fr < 3) @(posedge clk);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);                     // a pad: buttons and directions
	for (int i = 0; i < 3; i++) begin io_d <= (i == 0) ? 16'h02 : (i == 1) ? 16'h0035 : 16'h0; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0;
	while (fr < FRAMES) @(posedge clk);
	n = {ram(15'h1008), ram(15'h1009)};
	if (BAD == 0) begin
		if (emu.joystick_0 != 32'h35 || `G.players[7:0] != 8'hC5) fail("the pad");
		if (n < FRAMES - 4) fail("the picture's interrupts");
		if ({ram(15'h1000), ram(15'h1001)} < 100) fail("the main CPU's loop");
		if ({ram(15'h1010), ram(15'h1011)} != 0) fail("an interrupt that has no source");
		if (loud < 1000 || pcm < 5) fail("no sound");
		if ((CFG == 'h10 || CFG == 'h20) && pmc < 100) fail("no write to the YM2151");
		if (CFG == 1) begin
			for (int i = 0; i < 163; i++) if (score(i) !== save_[i]) fail("the saved scores in the work RAM");
			`G.u_work_ram.u_lo.mem[15'h1E0B] = 8'h5E;                                // the game changes a byte (0x123C17)
			osd = 1;                                                             // the menu opens: the core offers its scores
			k = 0; while (!emu.ioctl_upload_req && k < 20000000) begin @(posedge clk); k++; end
			if (!emu.ioctl_upload_req) fail("no save asked for"); else begin
				go = 0; save(8'd4, 163);
				for (int i = 0; i < 163; i++) if (got[i] !== (i == 7 ? 8'h5E : save_[i])) begin $display("SCORE %0d: %h, not %h", i, got[i], i == 7 ? 8'h5E : save_[i]); fail("a byte of the scores read back"); end
			end
		end
	end
	$display("END profile %h, turn %0d: %0d clocks run, %0d waits, %0d loops, %0d interrupts, %0d writes to the MSM6295, %0d clocks of YM2151 writes, sound on %0d clocks", CFG[7:0], ROT, runclk, waits,
		{ram(15'h1000), ram(15'h1001)}, n, pcm, pmc, loud);
	$display("CHIP %0d errors, %0d reads, %0d writes, %0d refreshes", c_err, c_rd, c_wr, c_ref);
`ifdef MISTER_DE25
	wrong += c_err;                                                          // the DE10's board has another chip
`endif
	if (wrong == 0) $display("PASS tumble_emu profile %h turn %0d", CFG[7:0], ROT); else $display("FAIL tumble_emu profile %h turn %0d: %0d wrong", CFG[7:0], ROT, wrong);
	$finish;
end
endmodule
