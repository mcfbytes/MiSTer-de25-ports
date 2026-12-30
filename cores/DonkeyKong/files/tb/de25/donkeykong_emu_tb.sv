// SPDX-License-Identifier: GPL-3.0-or-later
// The whole emu with the real hps_io, driven over HPS_BUS as Main drives it: the ROM set (index 0), the score configuration (3),
// the score file (4), the DIP switches (254), the game's number (1), the options, pads, pause, the menu's score extraction and the upload of the file.
// Built twice, with MISTER_DE25 and as the DE10 text: a signature of the running machine on every clock. All ROM data are made up.
`timescale 1ns/1ps
// the core's PLL: 49.147727 and 24.573864 MHz, rising edges together
module pll(input refclk, input rst, output reg outclk_0, output reg outclk_1, output reg locked);
initial begin outclk_0 = 0; outclk_1 = 0; locked = 0; #200 locked = 1; end
always #10.173 begin outclk_0 = ~outclk_0; if (outclk_0) outclk_1 = ~outclk_1; end
endmodule
`ifdef MISTER_DE25
// the device's clock gate (de25/ip/make-ip.sh): the enable is latched while the clock is low
module de25_clkgate(input wire inclk, input wire ena, output wire outclk);
reg en_l = 1'b0;
always @(*) if (!inclk) en_l = ena;
assign outclk = inclk & en_l;
endmodule
`endif

module donkeykong_emu_tb;
reg rst = 1; initial begin #4000 rst = 0; end
int FRAMES = 6, GAME = 0, SCORE = 1, SLEN = 0; bit [127:0] ST = 0; real TW = 37.0; string DIR = ".";

wire [383:0] bus;
wire clk = emu.clk_sys;
wire vclk, hs, vs, de, cep, fben, dclk, dwe, drd; wire [7:0] r, g, b, dbe, dbc; wire [1:0] sl; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi;
wire [12:0] ax, ay; reg dbusy = 0, osd = 0;
emu emu(.CLK_50M(1'b0),
	.RESET(rst), .HPS_BUS(bus), .CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
	.VGA_DE(de), .VGA_SL(sl), .VIDEO_ARX(ax), .VIDEO_ARY(ay), .AUDIO_L(al), .AUDIO_R(ar), .CLK_AUDIO(1'b0), .OSD_STATUS(osd),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(dbc), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(64'd0),
	.DDRAM_DOUT_READY(1'b0), .DDRAM_WE(dwe), .DDRAM_RD(drd));

// ---- the link: the download player's frames, and option, pad and upload words straight on the bus
reg w_v = 0, w_head = 0; reg [31:0] w_d = 0; wire a_go, own, hold, strobe; wire [3:0] sel; wire [15:0] din;
reg io_en = 0, fp_en = 0, io_st = 0; reg [15:0] io_d = 0;
hps_ocram_fplay #(.GAP(`GAP)) player(.clk_sys(clk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37]), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));
assign bus[31:16] = own ? din : io_d;
assign bus[33] = own ? strobe : io_st;
assign bus[34] = own ? sel[0] : io_en;
assign bus[35] = own ? sel[1] : fp_en;
assign bus[45:38] = 0;
assign bus[94:46] = 0;
int unsigned wrong = 0;
task automatic ck(input string what, input bit ok); $display("%s %s", ok ? "ok  " : "FAIL", what); if (!ok) wrong++; endtask
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 60000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] fw [0:257];
task automatic frame(input int n);
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (int j = 0; j < n; j += 2) entry(0, {(j + 1 < n) ? fw[j+1] : 16'd0, fw[j]});
endtask
reg [7:0] img [0:131071]; string ROM = "rom.bin";
task automatic load(input [15:0] ix, input int size); int n;
	fw[0] = 16'h55; fw[1] = ix; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h00FF; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {8'd0, img[p+i]};
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
task automatic read_file(input string name, output int size); int fd;
	fd = $fopen({DIR, "/", name}, "rb"); size = $fread(img, fd); $fclose(fd);
endtask
task automatic word(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); endtask
task automatic uio(input [15:0] op, input [127:0] v, input int n);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	word(op); for (int i = 0; i < n; i++) word(v[i*16 +: 16]);
	io_en <= 0; repeat (6) @(posedge clk);
endtask
task automatic fio(input [15:0] op, input [15:0] v);
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); word(op); word(v); fp_en <= 0; repeat (6) @(posedge clk);
endtask

// ---- the running machine, signed on every clock from the board's start on
longint unsigned sig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, dsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, loud = 0, fr = 0, dots = 0, lit = 0, ndd = 0, whole = 0, nw = 0, hsw = 0, irq = 0, vram = 0;
real free_at = 0.0; reg go = 0, stop = 0, ddr_end = 0, iq = 1, hq = 0, wq = 0;
wire on = !emu.reset;
`define C emu.dkong
wire [127:0] cpu = {`C.W_CPU_A, `C.ZDO, `C.ZDI, `C.W_H_CNT, `C.W_VF_CNT, `C.W_CPU_NMIn, `C.W_OBJ_DAT, `C.SND_ROM_A, `C.WAV_ROM_A,
	emu.pause_cpu, emu.hs_write_enable, emu.AUDIO_S, 22'd0};
wire [63:0] hsc = {emu.hs_address, emu.pause_cpu ? emu.hs_data_out : 8'd0, emu.hs_data_in, emu.hs_write_enable, emu.hs_configured, 30'd0};
wire [63:0] pic = {cep & de ? {r, g, b} : 24'd0, hs, vs, de, cep, sl, ax, ay, 8'd0};
reg started = 0;      // the clock the CPUs run on
always @(posedge clk) begin
	if (on && !go && started) begin go <= 1; $display("SIG start"); end
	if (go && !stop) begin
		runclk <= runclk + 1;
		sig <= (sig ^ cpu[63:0] ^ {cpu[64 +: 32], cpu[96 +: 32]} ^ hsc ^ {32'd0, al, ar}) * 64'h100000001b3 + (sig >> 47);
		if (al != 0) loud <= loud + 1;
		iq <= `C.W_CPU_NMIn; hq <= emu.hs_write_enable; wq <= `C.W_CPU_WRn;
		if (iq && !`C.W_CPU_NMIn) irq <= irq + 1;
		if (wq && !`C.W_CPU_WRn && `C.W_CPU_A[15:10] == 6'b011101) vram <= vram + 1;
		if (emu.hs_write_enable && !hq) hsw <= hsw + 1;
		if (runclk % 50000 == 0) $display("SIG %0d %h", runclk, sig);
	end
end
reg vq = 0, cut = 0; int WANT;
initial begin #1000; WANT = 0; void'($value$plusargs("dots=%d", WANT)); end
int unsigned nv = 0;
always @(posedge vclk) if (go && !stop) begin
	nv <= nv + 1; vsig <= (vsig ^ pic) * 64'h100000001b3 + (vsig >> 47);
	if (nv % 200000 == 199999) $display("SIG video %0d %h", nv, vsig);
	vq <= vs; if (!on) cut <= 1;
	if (cep && de) begin dots <= dots + 1; if ({r, g, b} != 0) lit <= lit + 1; end
	if (vs && !vq) begin
		fr <= fr + 1; $display("PIC frame %0d: %0d dots, %0d lit, %0d DDR writes", fr, dots, lit, ndd);
		if (fr > 2 && !cut && on && !ddr_end) begin whole <= whole + 1;
			if (int'(dots) != WANT && WANT != 0 || lit < 1000) begin wrong <= wrong + 1; $display("     dots"); end
			if (ndd != (emu.no_rotate ? 0 : dots)) begin wrong <= wrong + 1; $display("     DDR writes lost"); end end
		dots <= 0; lit <= 0; ndd <= 0; cut <= 0;
	end
end
// the DDR port takes a word in TW ns, and nothing for 2 us of every 20; a held word must not change. The DE10's text writes without looking at BUSY
reg was = 0; reg [100:0] held; int unsigned moved = 0;
always @(posedge dclk) begin
	if (dwe && !dbusy) begin
		if (!(vs && !vq)) ndd <= ndd + 1; free_at = ((free_at > $realtime - 20.3) ? free_at : $realtime) + TW;
		if (!ddr_end) begin nw <= nw + 1; dsig <= (dsig ^ ddi ^ {dad, 27'd0, dbe}) * 64'h100000001b3 + (dsig >> 47); if (nw % 20000 == 0) $display("DDR %0d %h", nw, dsig); end
	end
`ifdef MISTER_DE25
	if (was && on && {dwe, dad, ddi, dbe[7:1]} !== held) moved <= moved + 1;
	was <= dwe & dbusy; held <= {dwe, dad, ddi, dbe[7:1]};
	dbusy <= ($realtime + 20.3 < free_at) || ($rtoi($realtime) % 20000) < 2000;
`endif
end

// ---- the score file as Main reads it
reg [7:0] up [0:255];
task automatic upload(input int size);
	fio(16'h55, 16'd4); fio(16'h53, 16'h00AA);
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); word(16'h54);
	for (int i = 0; i < size; i++) begin word(16'd0); repeat (8) @(posedge clk); up[i] = bus[7:0]; end
	fp_en <= 0; repeat (6) @(posedge clk);
	fio(16'h53, 16'h0000);
endtask

initial begin int size, k, fs, bad; bit [15:0] a; bit held_ok; reg [7:0] file0 [0:255];
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("st=%h", ST)); void'($value$plusargs("tw=%f", TW)); void'($value$plusargs("dir=%s", DIR));
	void'($value$plusargs("game=%d", GAME)); void'($value$plusargs("rom=%s", ROM)); void'($value$plusargs("score=%d", SCORE));
	repeat (400) @(posedge clk);
	uio(16'h1E, ST | 128'd1, 8);
	img[0] = 8'(GAME); load(16'd1, 1);
	read_file(ROM, size); ck("the ROM set has its length", size == 'h15000); load(16'd0, size);
	read_file("cfg.bin", size); load(16'd3, size);
	read_file("dump.bin", size); SLEN = size; for (int i = 0; i < SLEN; i++) file0[i] = img[i]; load(16'd4, size);
	img[0] = 8'h80; load(16'd254, 1);
	repeat (1000) @(posedge clk);
	ck("loaded, and the board waits", !on && emu.hs_configured);
	ck("the game's number", {emu.mod_dkjr, emu.mod_dk3, emu.mod_radarscope, emu.mod_pestplace} == {GAME == 1, GAME == 2, GAME == 3, GAME == 4});
	uio(16'h1E, ST, 8); started = 1;
	k = 0; while (!on && k < 20000) begin @(posedge clk); k++; end
	ck("the board starts", on); ck("the DIP switches", emu.sw[0] == 8'h80);
	while (fr < 6) @(posedge clk);      // the programs run by now, and the MCUs are out of reset
	// pads: fire, start, coin, directions, held while the programs run
	for (int i = 0; i < 8; i++) begin if (!$test$plusargs("nopad")) uio(16'h02, 128'd1 << i, 2); repeat (4000) @(posedge clk); uio(16'h02, 128'd0, 2); repeat (2000) @(posedge clk); end
	uio(16'h02, 128'h100, 2); uio(16'h02, 128'd0, 2); repeat (300) @(posedge clk);
	held_ok = emu.pause_cpu; a = `C.W_CPU_A;
	repeat (20000) begin @(posedge clk); if (`C.W_CPU_A != a) held_ok = 0; end
	uio(16'h02, 128'h100, 2); uio(16'h02, 128'd0, 2); repeat (300) @(posedge clk);
	ck("the pause button stops the CPU and lets it go", held_ok && !emu.pause_cpu);
	fs = fr; while (fr < fs + 2) @(posedge clk);
	if (SCORE != 0) ck("the score file has been written into the RAM", hsw >= SLEN);
	// the menu opens: pause, the scores are read back from the RAMs and compared
	osd <= 1; repeat (3000) @(posedge clk); ck("an open menu pauses", emu.pause_cpu); repeat (3000) @(posedge clk);
	upload(SLEN);
	bad = 0; for (int i = 0; i < SLEN; i++) begin if (up[i] !== file0[i]) bad++; sig = (sig ^ {56'd0, up[i]}) * 64'h100000001b3; end
	if (SCORE != 0) ck($sformatf("the uploaded file: %0d bytes differ from the one loaded, the program changes one", bad), bad >= 1 && bad < 4);
	$display("UP %h %h %h %h %h", up[0], up[3], up[4], up[5], up[SLEN-1]);
	osd <= 0; repeat (300) @(posedge clk);
	fs = fr; while (fr < fs + FRAMES) @(posedge clk);
	ddr_end = 1; stop = 1;
	uio(16'h1E, ST | 128'd1, 8); repeat (2000) @(posedge clk); ck("the menu's reset stops the board", !on);
	ck($sformatf("%0d blank NMIs and %0d writes to 7400-77FF", irq, vram), irq > 5 && vram > 1000);
	ck($sformatf("sound: on for %0d of %0d clocks", loud, runclk), loud > runclk / 100);
	ck($sformatf("%0d whole frames, picture and DDR writes counted", whole), whole > 1);
	ck("the picture is turned as the menu and the game say", fben === !emu.no_rotate);
`ifdef MISTER_DE25
	ck($sformatf("a DDR write is held while the port is busy, %0d changed", moved), moved == 0);
	ck("no dot of the turned picture lost", !emu.screen_rotate.wq_lost);
	ck("the SDRAM pins are at rest", {emu.SDRAM_CKE, emu.SDRAM_CLK, emu.SDRAM_nCS} === 3'b001);
`endif
	$display("%s donkeykong_emu, %0d clocks run", wrong == 0 ? "PASS" : "FAIL", runclk); $finish; forever @(posedge clk);
end
endmodule
