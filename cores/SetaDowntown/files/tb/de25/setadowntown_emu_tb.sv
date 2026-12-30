// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/setadowntown_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, the ROM image copied from the DDR or sent
// as bytes, the strict SDRAM chip and made-up ROM data. Built twice, with MISTER_DE25 and without it: the signatures must agree.
`timescale 1ps/1ps
`include "setadowntown_emu.vh"
// 96 MHz twice, the second at the phase of de25/core_mhz, and 48 MHz
module setadowntown_clocks(output reg o0, o1, o2, o3, output reg locked);
localparam integer H = 5208;
integer n = 0;
initial begin o0 = 0; o2 = 0; locked = 0; forever begin #H o0 = 1; o2 = ~o2; n = n + 1; locked = n >= 400; #H o0 = 0; end end
initial begin o1 = 0; #(H + `PHASE); forever begin o1 = 1; #H o1 = 0; #H; end end
initial begin o3 = 0; #(H + 8594); forever begin o3 = 1; #H o3 = 0; #H; end end
endmodule
`ifdef MISTER_DE25
module de25_pll_core(input refclk, rst, output outclk_0, outclk_1, outclk_2, output locked);
setadowntown_clocks c(.o0(outclk_0), .o1(outclk_1), .o2(outclk_2), .o3(), .locked(locked));
endmodule
`else
module pll(input refclk, rst, output outclk_0, outclk_1, outclk_2, outclk_3, output locked);
setadowntown_clocks c(.o0(outclk_0), .o1(outclk_1), .o2(outclk_2), .o3(outclk_3), .locked(locked));
endmodule
`endif

module setadowntown_emu_tb;
int G = 28, FRAMES = 8, BAD = 0, BYTES = 0, ALL = 0, SIZE = 'h20000; reg [127:0] OPT = 0;
string rom, chipf;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1;
wire [12:0] A; wire [1:0] BA; wire ML, MH, CS, WE, RAS, CAS, CK, CKE; wire [15:0] DQ, dqo; wire dqoe;
wire vclk, hs, vs, de, cep, fben, dclk, dwe; wire [7:0] r, g, b, dbe; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi; reg dbusy = 0, dready = 0; wire drd; reg [63:0] ddo = 0;
wire [383:0] bus; reg fbvbl = 0; wire [31:0] fbb;
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(1'b0), .PLL_REFRST(1'b0),
`endif
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(1'b0), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_VBL(fbvbl), .FB_LL(1'b0), .FB_BASE(fbb), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(ddo), .DDRAM_DOUT_READY(dready), .DDRAM_WE(dwe), .DDRAM_RD(drd),
	.SDRAM_CLK(CK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_nCS(CS), .SDRAM_nCAS(CAS),
	.SDRAM_nRAS(RAS), .SDRAM_nWE(WE));
`define C emu.seta_core
`define M emu.seta_core.u_sdram.u_sdram
wire ctl_oe = `M.dq_oe;
assign DQ = (dqoe && !ctl_oe) ? dqo : 16'hzzzz;
`ifdef MISTER_DE25
setadowntown_sdram_model #(.PLAIN(1)) chip
`else
setadowntown_sdram_model #(.PLAIN(1), .STRICT(0)) chip
`endif
	(.clk_pin(CK), .cke(CKE), .cs_n(CS), .ras_n(RAS), .cas_n(CAS), .we_n(WE), .ba(BA), .a(A), .dqm({MH, ML}), .dq_i(DQ), .dq_i_oe(ctl_oe), .dq_o(dqo), .dq_o_oe(dqoe));

// ---- the link: the download player's frames, and the status words straight on the bus
wire clk = emu.clk_sys;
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
task automatic fail(input string s); wrong++; if (wrong < 12) $display("FAIL %s at %0t", s, $time); endtask
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 90000000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] fw [0:257];
task automatic frame(input int n);
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (int j = 0; j < n; j += 2) entry(0, {(j + 1 < n) ? fw[j+1] : 16'd0, fw[j]});
endtask
reg [7:0] img [0:(1<<25)-1], want [0:(1<<25)-1], file [0:4095], got [0:4095]; int size;
task automatic load(input [7:0] ix, input int size, input int whole); int n;
	fw[0] = 16'h55; fw[1] = {8'd0, ix}; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {8'd0, whole != 0 ? img[p+i] : file[p+i]};
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk); while (bus[37]) @(posedge clk);
endtask
task automatic status(input [127:0] v);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i < 9; i++) begin io_d <= (i == 0) ? 16'h1e : v[(i-1)*16 +: 16]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask
// the ROM as Main sends it with an address in the MRA: the length first, the bytes straight into the DDR, then the end
task automatic load_ddr(input int size);
	fw[0] = 16'h55; fw[1] = 16'h0000; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h0001; fw[2] = size[15:0]; fw[3] = {5'd0, size[26:16]}; frame(4);
	repeat (500) @(posedge clk);
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
	while (bus[37]) @(posedge clk);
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

// ---- the running machine, signed on every clk_sys from the moment the reset ends
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, wsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0, colours = 0, words = 0; reg vs_q = 0, de_q = 0, go = 0;
reg [23:0] rgb_q = 0; reg [15:0] al_q = 0;
wire [255:0] now = {`C.rom_req, `C.rom_addr, `C.rom_valid, `C.io_req, `C.io_we, `C.io_addr, `C.io_wdata, `C.io_uds, `C.io_lds, `C.wram_wel, `C.wram_weh, `C.wram_addr,
	`C.dbg_cpu_stb, `C.dbg_cpu_addr, `C.dbg_cpu_data, `C.spr_req, `C.spr_addr, `C.tile_req, `C.tile_addr, `C.snd_rom_req, `C.sub_rom_req, `C.sub_rom_addr, `C.dt_ym_we, `C.dt_ym_wdata, `C.u_sub.a, `C.u_sub.rw_n, `C.u_sub.step, `C.iack, `C.ipl_level, `C.nvram_save,
	emu.core_ce, emu.core_hs, emu.core_vs, emu.core_hb, emu.core_vb, emu.core_r, emu.core_g, emu.core_b};
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2} ^ {now[255:192] << 3}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);     // the core's outputs, after all its video modules
	al_q <= al; if (al != al_q) loud <= loud + 1;
	if (runclk % 200000 == 0) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
end
int unsigned clocks = 0; always @(posedge clk) clocks <= clocks + 1;
always @(posedge clk) if (bus[37]) waits <= waits + 1;
int LN, WD; always_comb begin LN = `LINES; WD = 384; end
wire hq = OPT[46:44] == 1, turned = `TURNED;
always @(posedge vclk) if (go) begin
	fbvbl <= (runclk % 1600000) < 60000;
	if (cep) begin
		vs_q <= vs; de_q <= de; rgb_q <= {r, g, b};
		if (de) begin pix <= pix + 1; if ({r, g, b} != 0) nonblack <= nonblack + 1; if ({r, g, b} != rgb_q) colours <= colours + 1; end
		if (de && !de_q) lines <= lines + 1;
		if (vs && !vs_q) begin
			fr <= fr + 1;
			$display("PIC frame %0d: %0d lines, %0d pixels, %0d not black, %0d changes, %0d DDR writes", fr, lines, pix, nonblack, colours, ndd);
			if (fr > 1 && (lines != (hq ? 2 : 1) * LN || pix != (hq ? 4 : 1) * LN * WD)) fail("the picture's size");
			if (fr > 6 && (nonblack < 20000 || colours < 10000)) fail("the picture is empty");
`ifdef MISTER_DE25
			if (fr > 7 && turned && ndd != pix) fail("the turned picture's writes");
`endif
			if (!turned && (ndd != 0 || fben)) fail("a turned picture where none is wanted");
			pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0; colours <= 0;
		end
	end
	if (dwe && !dbusy) ndd <= ndd + 1;
end
// the DDR, on whatever clock the core gives it: a write now and then waits, a read is answered after some 500 ns
int unsigned dwait = 0; reg [28:0] rad; reg dpend = 0; reg [7:0] dn = 0; reg was = 0; reg [101:0] held = 0;
always @(posedge dclk) begin
	dn <= dn + 8'd1; dbusy <= dn[2:0] == 0; dready <= 0;
`ifndef MISTER_DE25
	if (emu.ldr_active) dbusy <= 0;                                           // upstream's ddram_phy loses a request that meets BUSY and stands still
`endif
	if (drd && dwe) fail("a read and a write at once");
	if (dwe && dad[28:22] != 7'b0010010) fail("a DDR write outside the picture's buffers");
	if (drd && !dbusy) begin
		if (dpend) fail("a second read"); if (dad[28:22] != 7'h18 && dad[28:22] != 7'h19) fail("a DDR read outside the image");
		dpend <= 1; rad <= dad; dwait <= 10 + dn[3:0]; words <= words + 1; end
	if (dpend) begin if (dwait == 0) begin dpend <= 0; dready <= 1; for (int k = 0; k < 8; k++) ddo[8*k +: 8] <= img[(rad - 29'h6000000) * 8 + k]; end else dwait <= dwait - 1; end
`ifdef MISTER_DE25
	if (was && held != {drd, dwe, dad, ddi, dbe[7:1]}) fail("a request changed while the port was busy");
	was <= (drd || dwe) && dbusy; held <= {drd, dwe, dad, ddi, dbe[7:1]};
`endif
end

function automatic [31:0] wr32(input int byte_ofs); return {`C.wram[byte_ofs / 2], `C.wram[byte_ofs / 2 + 1]}; endfunction
int unsigned n0, n1, spur, irq[8], sub[8];
int fd, k, m;
initial begin
	void'($value$plusargs("g=%d", G)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%h", BAD)); void'($value$plusargs("bytes=%d", BYTES));
	void'($value$plusargs("all=%d", ALL)); void'($value$plusargs("opt=%h", OPT)); void'($value$plusargs("rom=%s", rom)); void'($value$plusargs("chip=%s", chipf));
	fd = $fopen(rom, "rb"); size = $fread(img, fd); $fclose(fd); fd = $fopen(chipf, "rb"); m = $fread(want, fd); $fclose(fd);
	if (size < 'h20000 || size != m) begin $display("FAIL no image"); $finish; end
	if (ALL != 0) SIZE = size; else if (BYTES != 0) SIZE = 'h10000;
	repeat (1000) @(posedge clk);
	status(128'd1 | OPT); rst <= 0;                                           // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	k = 0; while (!(`M.mode == 0 && `M.reset == 0 && chip.ready) && k < 100000) begin @(posedge clk); k++; end
	if (!chip.ready) fail("the SDRAM's start-up");
	repeat (2000) @(posedge clk);
	file[0] = 8'(G); load(8'd1, 1, 0);
	for (int i = 0; i < 8; i++) file[i] = 8'(8'hB1 + 7 * i);
	load(8'd254, 8, 0);
	if (BYTES != 0) load(8'd0, SIZE, 1); else load_ddr(size);
	status(OPT);                                                              // the copy starts when the reset ends
	repeat (200) @(posedge clk);
	k = 0; while ((emu.ldr_active || !emu.rom_loaded) && k < 200000000) begin @(posedge clk); k++; end
	if (!emu.rom_loaded) begin fail("the ROM's load"); $finish; end
	repeat (100) @(posedge clk);
	status(128'd1 | OPT);
	if (BYTES == 0 && words < SIZE / 8) fail("the image was not read from the DDR");
	for (int i = 0; i < SIZE; i += 2) if (`CHECKED && chip.mem[i >> 1] !== {want[i+1], want[i]}) begin if (wrong < 5) $display("  word %h: %h, not %h%h", i, chip.mem[i >> 1], want[i+1], want[i]); fail("a word of the image in the SDRAM"); end
	for (int i = SIZE; i < size; i += 2) chip.mem[i >> 1] = {want[i+1], want[i]};
	if (BAD != 0) chip.mem[BAD >> 1] = ~chip.mem[BAD >> 1];
	if (`SAVE != 0) begin                                                     // the save file goes in and comes out again
		for (int i = 0; i < `SAVE; i++) file[i] = 8'(i * 7 + (i >> 5) + 3);
		load(`SAVEIX, `SAVE, 0);
		for (int i = 0; i < `SAVE; i += 2) if (`SAVEAT(i / 2) !== {file[i], file[i+1]}) fail("a word of the save file");
		save(`SAVEIX, `SAVE);
		for (int i = 0; i < `SAVE; i++) if (got[i] !== file[i]) fail("a byte of the save file read back");
	end
	// both texts leave the reset at the same place of the free counters: the dividers and the picture's clock; the refresh is set
	k = 0; while (!(`M.rfs_cnt > 100 && `M.rfs_cnt < 300 && `M.state == 0 && `FREE) && k < 6000000) begin @(posedge clk); k++; end
	if (k == 6000000) fail("no common start");
	`M.rfs_cnt = 50; `M.rfs = 0; `M.rfs2 = 0; `SETFREE
	status(OPT);
	go = 1;
	while (fr < FRAMES) @(posedge clk);
	n0 = wr32('h2000); spur = wr32('h2120); for (int i = 0; i < 8; i++) irq[i] = wr32('h2100 + 4 * i);
	for (int i = 0; i < 8; i++) sub[i] = `C.wram[16'h1016 + i][7:0];
	if (BAD == 0) begin
		if (n0 < 100) fail("the CPU does not run");
		if (irq[`IRQA] < 3 || irq[`IRQB] < 3) fail("no interrupts");
		if (spur != 0) fail("an interrupt that has no source");
		if (G != 8 && {`C.wram[16'h1012][7:0], `C.wram[16'h1013][7:0]} !== 16'hB1B8) fail("the DIP switches, read by the CPU");
		if (G == 8 && {sub[5][7:0], sub[6][7:0]} != 16'hB1B8) fail("the DIP switches, read by the 65C02");
		if (G != 7 && (sub[0] == 0 || sub[1] == 0 || sub[2] == 0)) fail("the 65C02's loop, IRQ or NMI");
		if (G != 7 && sub[4][7:0] != 8'(8'h5A + 8'hC3) && G != 8) fail("the two latches");
		if (G == 7 && (sub[0] == 0 || sub[1] == 0)) fail("no answer of the 65C02 through its latch");
		if (`C.u_sub.tick_overflow) fail("the 65C02's clock");
`ifdef MISTER_DE25
		if (`C.u_sub.u_shared.ram.lost) fail("a write to the shared RAM lost");
`endif
		$display("SUB %h %h %h %h %h %h", sub[0], sub[1], sub[2], sub[3], sub[4], sub[5]);
		if (loud < 500) fail("no sound");
		if (`SAVE != 0) begin save(`SAVEIX, `SAVE); sig = sig ^ 1; for (int i = 0; i < `SAVE; i++) sig = (sig ^ 64'(got[i])) * 64'h100000001b3; $display("SAVED %h", sig); end
`ifdef MISTER_DE25
		if (emu.screen_rotate_two.wq_lost) fail("a pixel of the turned picture lost");
`endif
	end
	$display("END game %0d opt %h: %0d clocks run, %0d waits, %0d loops, interrupts %0d %0d %0d, %0d words from the DDR, %0d reads, %0d refreshes, longest gap %0d ns, sound changed %0d times, sig %h %h",
		G, OPT, runclk, waits, n0, irq[1], irq[2], irq[4], words, chip.reads, chip.refreshes, chip.worst_ref / 1000, loud, sig, asig);
	if (wrong + chip.errors == 0) $display("PASS setadowntown_emu game %0d", G); else $display("FAIL setadowntown_emu game %0d: %0d wrong, %0d chip errors", G, wrong, chip.errors);
	$finish;
end
endmodule
