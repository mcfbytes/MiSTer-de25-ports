// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/airbustr_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, the ROM image word by word through it,
// the strict SDRAM chip and a made-up image (airbustr_prog.py). Built twice, with MISTER_DE25 and without it: the signatures must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module airbustr_pll(input wire refclk, rst, output wire clk, sdram_clk, locked);
de25_pll_core p(.refclk(refclk), .rst(1'b0), .outclk_0(clk), .outclk_1(sdram_clk), .locked(locked));
endmodule
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
`endif
// 48 MHz twice, the second at the phase of de25/core_mhz (DE10: 6.25 ns). The DE10 text locks 98 clocks later: it lacks the two
// flops on the lock, and its start-up is 96 clocks shorter (two refreshes for each chip, not eight).
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, output reg locked);
localparam integer H = 10416;
integer n = 0;
initial begin outclk_0 = 0; locked = 0; forever begin #H outclk_0 = 1; n = n + 1; locked = n >= `LOCK; #H outclk_0 = 0; end end
initial begin outclk_1 = 0; #(H + `PHASE); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
endmodule

module airbustr_emu_tb;
localparam integer FULL = 'h220000;
int SIZE = `IMAGE;                         // what the loader takes; the rest of the chip is filled by hand
int unsigned ROT = 0, FX = 0, FRAMES = 8, BAD = 0;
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
wire ctl_oe = emu.dq_oe;
assign DQ = (dqoe && !ctl_oe) ? dqo : 16'hzzzz;
`ifdef MISTER_DE25
airbustr_sdram_model #(.DI(3000)) chip
`else
airbustr_sdram_model #(.STRICT(0), .KEEP(1), .DI(3000)) chip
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
wire [127:0] OPT = (128'(ROT) << 44) | (128'(FX) << 50);                             // Rotation: 0 as it is, 1 and 2 turned, 3 = 180; the scandoubler's effect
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
reg [7:0] img [0:FULL-1], file [0:255], save_ [0:63];
task automatic load(input [7:0] ix, input int size); int n;
	dat[0] = 16'h55; dat[1] = {8'd0, ix}; frame(2);
	dat[0] = 16'h53; dat[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 512) ? 512 : size - p;                                   // 16-bit words: two bytes in each
		dat[0] = 16'h54; for (int i = 0; i < n; i += 2) dat[i/2+1] = {file[p+i+1], file[p+i]};
		frame(n / 2 + 1);
	end
	dat[0] = 16'h53; dat[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
task automatic status(input [127:0] v);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i < 9; i++) begin io_d <= (i == 0) ? 16'h1e : v[(i-1)*16 +: 16]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask

// the ROM as Main sends it without an address in the MRA: in frames of 256 words
task automatic load_rom(input int size); int n;
	dat[0] = 16'h55; dat[1] = 16'h0000; frame(2);
	dat[0] = 16'h53; dat[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += 512) begin
		dat[0] = 16'h54; for (int i = 0; i < 512; i += 2) dat[i/2+1] = {img[p+i+1], img[p+i]};
		frame(257);
	end
	dat[0] = 16'h53; dat[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
task automatic fp(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); while (bus[37]) @(posedge clk); repeat (2) @(posedge clk); endtask
task automatic save(input [7:0] ix, input int size);                                     // the save file read back into got
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); fp(16'h55); fp({8'd0, ix}); fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h53); fp(16'h00AA); fp_en <= 0; repeat (6) @(posedge clk); while (bus[37]) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h54);
	for (int i = 0; i < size; i += 2) begin fp(16'h0); {got[i+1], got[i]} = bus[15:0]; end
	fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h53); fp(16'h0000); fp_en <= 0; repeat (6) @(posedge clk);
endtask
reg [7:0] got [0:255];

// ---- the running machine, signed on every clk_sys from the moment the CPUs may go
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, msig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0, colours = 0, faults = 0; reg vs_q = 0, de_q = 0, go = 0;
reg [23:0] rgb_q = 0;
`define G emu.game
wire [255:0] now = {`G.cpu_addr, `G.cpu_data, `G.cpu_req_valid, `G.cpu_req_ready, `G.cpu_rsp_valid, `G.cpu_rsp_data, `G.m1_n, `G.mreq_n, `G.iorq_n, `G.rd_n, `G.wr_n, `G.wait_n,
	`G.main_irq, `G.sub_irq, `G.sub_nmi, `G.sound_irq, `G.sound_nmi, `G.main_vector, `G.coin_outputs, `G.scroll_x0, `G.scroll_y1, `G.snd_req_valid, `G.snd_rsp_valid, `G.oki_rom_addr, `G.oki_rom_ok,
	`G.storage_object_req_valid, `G.storage_object_rsp_valid, `G.storage_tile_req_valid, `G.storage_tile_rsp_valid, `G.line_ready, `G.object_completed,
	emu.raw_ce_pixel, emu.raw_hs, emu.raw_vs, emu.raw_de, emu.renderer_rgb, `G.score_pause, `G.feature_error};
wire [63:0] masked = {dbe[7] ? ddi[63:32] : 32'd0, dbe[0] ? ddi[31:0] : 32'd0};
longint unsigned wsig = 64'hcbf29ce484222325; int unsigned wn = 0, vn = 0;
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2} ^ {now[255:192] << 3}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);     // the core's outputs, after all its video modules
	if (al != 0) loud <= loud + 1;
	if (runclk % 100000 == 0) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
	if (emu.eof) $display("FB %0d %b %h %0d %0d %0d %0d %b", runclk, fben, fbase, fw, fh, fst, ffm, fbl);
	if (dwe && !dbusy) begin                                                 // the framebuffer's words in their order, not their clocks
		wsig <= (wsig ^ {dad, dbe, 27'd0} ^ masked) * 64'h100000001b3 + (wsig >> 47); wn <= wn + 1;
		if (wn % 5000 == 4999) $display("WR %0d %h", wn, wsig);
	end
	if (emu.graphics_protocol_error || emu.alignment_error || emu.feature_error || emu.platform_metadata_error || led) if (faults == 0) begin faults <= 1; fail("an error flag"); end
end
always @(posedge clk) if (`G.reset || !go) begin vn <= 0; vbl <= 0; end else begin vn <= (vn == 799999) ? 0 : vn + 1; vbl <= vn < 30000; end      // the HDMI side: 60 Hz
always @(posedge clk) if (bus[37]) waits <= waits + 1;
always @(posedge vclk) if (cep && go) begin
	vs_q <= vs; de_q <= de; rgb_q <= {r, g, b};
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) nonblack <= nonblack + 1; if ({r, g, b} != rgb_q) colours <= colours + 1; end
	if (de && !de_q) lines <= lines + 1;
	if (vs && !vs_q) begin
		fr <= fr + 1;
		$display("PIC frame %0d: %0d lines, %0d pixels, %0d not black, %0d changes, %0d DDR writes", fr, lines, pix, nonblack, colours, ndd);
		if (fr > 1 && (lines != (FX == 0 ? 224 : 448) || pix != lines * (FX == 1 ? 512 : 256))) fail("the picture's size");
		if (fr > 4 && (nonblack < 20000 || colours < 10000)) fail("the picture is empty");
		if (fr > 6 && ndd != ((ROT == 1 || ROT == 2) ? 224 * 256 : 0)) fail("the framebuffer's writes");
		if (fr > 9 && (fben != (ROT == 1 || ROT == 2) || fbl)) fail("the framebuffer's switch");
		pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0; colours <= 0;
	end
end
// the DDR: a write takes 72 ns and more, a read is answered after some 500 ns; the same on both boards' builds
int unsigned dwait = 0; reg [28:0] rad; reg dpend = 0; reg [7:0] dn = 0;
always @(posedge clk) begin
	dn <= dn + 8'd1; dbusy <= dn[1:0] == 0; dready <= 0;
	if (dwe && !dbusy && go) ndd <= ndd + 1;
	if (drd && !dbusy) begin dpend <= 1; rad <= dad; dwait <= 20 + dn[3:0]; end
	if (dpend) begin if (dwait == 0) begin dpend <= 0; dready <= 1; for (int k = 0; k < 8; k++) ddo[8*k +: 8] <= img[(rad - 29'h6000000) * 8 + k]; end else dwait <= dwait - 1; end
end
function automatic [7:0] ram(input [11:0] at); ram = `G.machine.board.memory.devram[at]; endfunction

initial begin int k, n; string f; reg [7:0] e [0:23];
	void'($value$plusargs("rot=%d", ROT)); void'($value$plusargs("fx=%d", FX)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD));
	void'($value$plusargs("rom=%s", f)); n = $fopen(f, "rb"); if ($fread(img, n) != FULL) begin $display("FAIL no image"); $finish; end
	while (!emu.initialized) @(posedge clk);
	$display("TIME initialized at %0d", $time);
	repeat (9000) @(posedge clk);
	status(128'd1 | OPT);                                                     // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	// the MRA's order: the set's number (1), the score entry (3), the scores (4), the image (0), the DIP switches (254)
	file[0] = 8'd1; file[1] = 0; load(8'd1, 2);
	for (int i = 0; i < 24; i++) e[i] = 0;
	e[5] = 1; e[11] = 1; e[13] = 1; e[14] = 1; e[18] = 8'hE1; e[19] = 8'h60; e[20] = 8'h40; e[21] = 1; e[22] = 1;
	for (int i = 0; i < 24; i++) file[i] = e[i];
	load(8'd3, 24);
	for (int i = 0; i < 64; i++) save_[i] = (i == 0) ? 8'd1 : (i % 8 >= 5) ? 8'(8'h50 + i / 4) : 8'(i * 7 + 3);
	for (int i = 0; i < 64; i++) file[i] = save_[i];
	load(8'd4, 64);
	load_rom(SIZE);
	k = 0; while (!emu.game.image_valid && k < 200000000) begin @(posedge clk); k++; end
	if (!emu.game.image_valid || led || emu.loaded_set != 3'd1) begin fail("the ROM's load"); $finish; end
	for (int i = 0; i < SIZE; i += 2) if (chip.mem[i >> 1] !== {img[i+1], img[i]}) fail("a word of the image in the SDRAM");
	for (int i = SIZE; i < FULL; i += 2) chip.mem[i >> 1] = {img[i+1], img[i]};
	if (BAD != 0) emu.game.machine.storage.loader.main_rom[BAD] = ~emu.game.machine.storage.loader.main_rom[BAD];
	file[0] = 8'hFE; file[1] = 8'hF5; load(8'd254, 2);
	if ({emu.dsw2, emu.dsw1} != 16'hF5FE) fail("the DIP switches");
	go = 1;
	status(OPT);
	while (fr < 3) @(posedge clk);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);                     // a pad: buttons and directions
	for (int i = 0; i < 3; i++) begin io_d <= (i == 0) ? 16'h02 : (i == 1) ? 16'h0035 : 16'h0; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0;
	while (fr < FRAMES) @(posedge clk);
	if (BAD == 0) begin
		if (emu.joystick_0 != 32'h35) fail("the pad");
		if (`G.machine.board.memory.main_work['h020] < 1) fail("the main CPU does not run");
		if (`G.machine.board.memory.main_work['h010] < 8'(FRAMES - 4) || `G.machine.board.memory.main_work['h012] < 8'(FRAMES - 4)) fail("the main CPU's interrupts");
		if (`G.machine.board.memory.sub_work['h210] < 8'(FRAMES - 4) || `G.machine.board.memory.sub_work['h212] == 0) fail("the sub CPU's interrupts");
		if (`G.machine.board.memory.sub_work['h220] == 0) fail("no answer from the sound CPU");
		if (`G.machine.board.memory.sound_work['h010] == 0 || `G.machine.board.memory.sound_work['h012] == 0) fail("the sound CPU's interrupts");
		if (loud < 1000) fail("no sound");
		if (`G.sound.u_oki.u_ctrl.busy == 0) fail("no sample plays");
		if (`G.machine.board.memory.sub_work['h226] != 8'(~{2'b00, 2'b11, 1'b1, 1'b0, 1'b1, 1'b0})) fail("the pad at the sub CPU");
		if (emu.missed_lines != 0) fail("a line was not drawn in time");
		for (int i = 0; i < 64; i++) if (i != 8 && ram(12'h160 + 12'(i)) !== save_[i]) fail("the saved scores in the shared RAM");
		osd = 1;                                                             // the menu opens: the core offers its scores
		k = 0; while (!emu.score_upload_req && k < 20000000) begin @(posedge clk); k++; end
		if (!emu.score_upload_req) fail("no save asked for"); else begin
			go = 0; save(8'd4, 64);
			for (int i = 0; i < 64; i++) if (got[i] !== ram(12'h160 + 12'(i))) fail("a byte of the scores read back");
			if (got[8] === save_[8]) fail("the program's own score is not in the file");
		end
	end
	$display("END run %0d effect %0d: %0d clocks run, %0d waits, interrupts %0d %0d %0d, answers %0d, %0d SDRAM reads, %0d refreshes, sound on %0d clocks, late sprites %0d", ROT, FX, runclk, waits,
		`G.machine.board.memory.main_work['h010], `G.machine.board.memory.sub_work['h210], `G.machine.board.memory.sound_work['h010], `G.machine.board.memory.sub_work['h220], chip.reads, chip.refreshes, loud, emu.object_late_swaps);
	if (wrong + chip.errors == 0) $display("PASS airbustr_emu run %0d", ROT); else $display("FAIL airbustr_emu run %0d: %0d wrong, %0d chip errors", ROT, wrong, chip.errors);
	$finish;
end
endmodule
