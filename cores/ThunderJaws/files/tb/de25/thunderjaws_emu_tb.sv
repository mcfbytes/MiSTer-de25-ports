// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/thunderjaws_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, on the strict SDRAM chip and
// with made-up ROM data. Built twice, with MISTER_DE25 and without it: the signatures of the two running machines must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module thunderjaws_pll(input wire refclk, rst, output wire outclk_0, outclk_1, output wire locked);
de25_pll_core p(.refclk(refclk), .rst(1'b0), .outclk_0(outclk_0), .outclk_1(outclk_1), .locked(locked));
endmodule
`endif
// 42.95 MHz twice, the second at the phase of de25/core_mhz (the DE10 text turns its own clock round, so it gets the inverse).
// The sound's clock divider runs from power-up: the DE10 text locks two clocks later, as it lacks the two flops on the lock.
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, output reg locked);
localparam integer H = 11640;
integer n = 0;
initial begin outclk_0 = 0; locked = 0; forever begin #H outclk_0 = 1; n = n + 1; locked = n >= `LOCK; #H outclk_0 = 0; end end
`ifdef MISTER_DE25
initial begin outclk_1 = 0; #(H + `PHASE); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
`else
initial begin outclk_1 = 1; #(H + 5820); forever begin outclk_1 = 0; #H outclk_1 = 1; #H; end end
`endif
endmodule

module thunderjaws_emu_tb;
localparam integer SIZE = 'h380000;
int unsigned ROT = 0, FRAMES = 8, BAD = 0;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1, osd = 0; initial begin #400000 rst = 0; end
wire [12:0] A; wire [1:0] BA; wire ML, MH, CS, WE, RAS, CAS, CK, CKE; wire [15:0] DQ, dqo; wire dqoe;
wire vclk, hs, vs, de, cep, fben, dclk, dwe; wire [7:0] r, g, b, dbe; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi; reg dbusy = 0;
wire [383:0] bus;
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(1'b0), .PLL_REFRST(1'b0),
`endif
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(osd), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0), .DDRAM_WE(dwe),
	.SDRAM_CLK(CK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_nCS(CS), .SDRAM_nCAS(CAS),
	.SDRAM_nRAS(RAS), .SDRAM_nWE(WE));
wire ctl_oe = emu.board.memory.controller.dqoe_r;
assign DQ = (dqoe && !ctl_oe) ? dqo : 16'hzzzz;
`ifdef MISTER_DE25
thunderjaws_sdram_model #(.DI(3000)) chip
`else
thunderjaws_sdram_model #(.STRICT(0), .KEEP(1), .DI(3000)) chip
`endif
	(.clk_pin(CK), .cke(CKE), .cs_n(CS), .ras_n(RAS), .cas_n(CAS), .we_n(WE), .ba(BA), .a(A), .dqm({MH, ML}), .dq_i(DQ), .dq_i_oe(ctl_oe), .dq_o(dqo), .dq_o_oe(dqoe));

// ---- the link: the download player's frames, and the status words straight on the bus
wire clk = emu.clk_sys;
reg w_v = 0, w_head = 0; reg [31:0] w_d = 0; wire a_go, own, hold, strobe; wire [3:0] sel; wire [15:0] din;
reg io_en = 0, io_st = 0; reg [15:0] io_d = 0;
hps_ocram_fplay #(.GAP(`GAP)) player(.clk_sys(clk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37]), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));
assign bus[31:16] = own ? din : io_d;
assign bus[33] = own ? strobe : io_st;
assign bus[34] = own ? sel[0] : io_en;
assign bus[35] = own & sel[1];
assign bus[45:38] = 0;
assign bus[94:46] = 0;
int unsigned wrong = 0, waits = 0;
task automatic fail(input string s); wrong++; if (wrong < 12) $display("FAIL %s at %0t", s, $time); endtask
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 60000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] fw [0:257];
task automatic frame(input int n);
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (int j = 0; j < n; j += 2) entry(0, {(j + 1 < n) ? fw[j+1] : 16'd0, fw[j]});
endtask
reg [7:0] img [0:SIZE-1], file [0:4095];
task automatic load(input [7:0] ix, input int size); int n;
	fw[0] = 16'h55; fw[1] = {8'd0, ix}; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {8'd0, ix == 0 ? img[p+i] : file[p+i]};
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
task automatic status(input [127:0] v);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i < 9; i++) begin io_d <= (i == 0) ? 16'h1e : v[(i-1)*16 +: 16]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask

// ---- the made-up ROM: noise, and a program for each of the three CPUs
int pc;
task automatic w(input [15:0] v); img[pc] = v[15:8]; img[pc+1] = v[7:0]; pc += 2; endtask
task automatic l(input [31:0] v); w(v[31:16]); w(v[15:0]); endtask
task automatic a(input [15:0] op, input [31:0] v); w(op); l(v); endtask                                             // op and a long
task automatic mb(input [7:0] v, input [31:0] to); w(16'h13FC); w({8'd0, v}); l(to); endtask                         // move.b #v,to
task automatic mw(input [15:0] v, input [31:0] to); w(16'h33FC); w(v); l(to); endtask                                // move.w #v,to
task automatic br(input [15:0] op, input int to); w(op); w(16'(to - pc)); endtask                                    // bra.w, dbra
task automatic s(input [23:0] v, input int n); for (int i = 0; i < n; i++) begin img[pc] = v[8*(n-1-i) +: 8]; pc++; end endtask
task automatic program_; int t;
	// main CPU: a handler for each interrupt, then the tables of the machine, then a loop over ROM, RAM, registers and sound
	pc = 0; l(32'h00170000); l(32'h400); for (int i = 2; i < 64; i++) l(i == 28 ? 32'h300 : i == 30 ? 32'h320 : 32'h340);
	pc = 'h300; a(16'h33C0, 32'h3EFFFC); a(16'h52B9, 32'h160010); w(16'h4E73);                                       // level 4: scan line
	pc = 'h320; a(16'h3C39, 32'h260030); a(16'h33C6, 32'h160030); w(16'h5246); a(16'h33C6, 32'h360030); w(16'h4E73); // level 6: sound's answer
	pc = 'h340; a(16'h52B9, 32'h160040); w(16'h4E73);                                                                // any other: counted, none may come
	pc = 'h400; w(16'h46FC); w(16'h2700); a(16'h33C0, 32'h2E0000);
	mb(1, 32'h3FFD9C); mb(0, 32'h3FFD9C); mb(1, 32'h3FFDFF); mb(8'h95, 32'h3FFDFF);                                  // the score table's signature
	a(16'h41F9, 32'h3E0000); w(16'h323C); w(16'h03FF); a(16'h203C, 32'h3A7C5E11);
	t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); br(16'h51C9, t);                                                 // palette
	a(16'h41F9, 32'h3F0000); w(16'h323C); w(16'h3BFF);
	t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); br(16'h51C9, t);                                                 // video RAM to 3FEFFF
	mw(16'hBEEF, 32'h1F0000); mw(16'h005A, 32'h0E0002); a(16'h3E39, 32'h0E0010); a(16'h33C7, 32'h160020);            // EEPROM
	mw(16'h8000, 32'h3EFFC0); mw(16'h4410, 32'h3EFFD4); mw(16'h0050, 32'h3EFFC6);
	mw(16'h0005, 32'h360010); mw(16'h0011, 32'h360030);                                                              // the extra CPU goes, sound gets a command
	w(16'h46FC); w(16'h2000);
	t = pc; a(16'h52B9, 32'h160000); a(16'h33C0, 32'h2E0000);
	a(16'h0684, 32'h1236); a(16'h0284, 32'h7FFFE); w(16'h2244); w(16'hD651); a(16'hD679, 32'h160006); a(16'h33C3, 32'h160008);
	a(16'h0685, 32'h2346); a(16'h0285, 32'h7FFE); w(16'h2045); a(16'hD1FC, 32'h3F0000); w(16'h3083); w(16'hD650);   // a word of video RAM, there and back
	a(16'h3E39, 32'h3FFDA0); a(16'h33C7, 32'h160024); a(16'hD679, 32'h260010); a(16'hD679, 32'h260012);
	br(16'h6000, t);
	// extra CPU, its ROM at 0xA0000 of the image
	pc = 'hA0000; l(32'h0016F000); l(32'h400); for (int i = 2; i < 64; i++) l(32'h340);
	pc = 'hA0340; a(16'h52B9, 32'h160044); w(16'h4E73);
	pc = 'hA0400; t = pc; a(16'h52B9, 32'h160004); a(16'h0684, 32'h0A36); a(16'h0284, 32'h3FFFE); w(16'h2244); w(16'hD651); a(16'h33C3, 32'h160050);
	br(16'h6000, t);
	// sound CPU: YM2151 registers from ROM noise, a sample now and then; the NMI answers the main CPU
	pc = 'h330000 + 'hFFFA; s(24'h80F000, 3); s(24'hF080F0, 3); pc = 'h330000 + 'hF000;
	s(24'h78A2FF, 3); s(24'h9A, 1); s(24'hA905, 2); s(24'h8D042A, 3); s(24'hA93F, 2); s(24'h8D062A, 3); s(24'hA200, 2);
	t = pc; s(24'h8E0020, 3); s(24'hBD0040, 3); s(24'h8D0120, 3); s(24'hA010, 2); s(24'h88D0FD, 3); s(24'hE8, 1); s(24'hD000 | 24'(8'(t - pc - 2)), 2);
	s(24'hA908, 2); s(24'h8D0020, 3); s(24'hA978, 2); s(24'h8D0120, 3); s(24'hA981, 2); s(24'h8D002A, 3); s(24'hA910, 2); s(24'h8D002A, 3);
	s(24'hEE1000, 3); s(24'h4C0000 | {8'd0, t[7:0], t[15:8]}, 3);
	pc = 'h330000 + 'hF080; s(24'h48, 1); s(24'hAD0228, 3); s(24'h8D022A, 3); s(24'h6840, 2);
	for (int i = 0; i < 16; i += 4) begin pc = 'h340008 + 2*i; s(24'h000400, 3); s(24'h003000, 3); end               // the first sample's place
endtask

// ---- the running machine, signed on every clk_sys from the moment the CPUs may go
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, msig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0, colours = 0, faults = 0; reg vs_q = 0, de_q = 0, go = 0;
reg [23:0] rgb_q = 0;
reg [15:0] shared [0:32767];
`define G emu.board.game
wire [191:0] now = {`G.cpus.main_address, `G.cpus.main_data_out, `G.cpus.main_as, `G.cpus.main_rw, `G.cpus.extra_address, `G.cpus.extra_data_out,
	`G.cpus.extra_as, `G.cpus.extra_rw, `G.bus_reply, `G.bus_reply ? `G.bus_reply_data : 16'd0, `G.g_sound.sound.cpu_address, `G.g_sound.sound.cpu_dout,
	emu.board.memory.creq, emu.board.memory.cready, emu.board.memory.ca, emu.raw_ce, emu.raw_de, emu.raw_hs, emu.raw_vs, emu.raw_r, emu.raw_g, emu.raw_b,
	emu.paused, emu.hs_write, emu.nv_restore, emu.video_fault, emu.hs_pause};
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);     // the core's outputs, after all its video modules
	if (al != 0) loud <= loud + 1;
	if (emu.video_fault) faults <= faults + 1;
	if (`G.cpus.shared_request_valid && `G.cpus.shared_request_ready && !`G.cpus.arb_backend_read) begin
		if (`G.cpus.arb_backend_lanes[1]) shared[`G.cpus.arb_backend_address[15:1]][15:8] <= `G.cpus.arb_backend_data[15:8];
		if (`G.cpus.arb_backend_lanes[0]) shared[`G.cpus.arb_backend_address[15:1]][7:0] <= `G.cpus.arb_backend_data[7:0];
	end
	if (runclk % 200000 == 0) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
end
always @(posedge clk) if (bus[37]) waits <= waits + 1;
always @(posedge vclk) if (cep && go) begin
	vs_q <= vs; de_q <= de; rgb_q <= {r, g, b};
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) nonblack <= nonblack + 1; if ({r, g, b} != rgb_q) colours <= colours + 1; end
	if (de && !de_q) lines <= lines + 1;
	if (vs && !vs_q) begin
		fr <= fr + 1;
		$display("PIC frame %0d: %0d lines, %0d pixels, %0d not black, %0d changes, %0d DDR writes", fr, lines, pix, nonblack, colours, ndd);
		if (fr > 1 && (lines != 240 || pix != 240 * 336)) fail("the picture's size");
		if (fr > 6 && (nonblack < 20000 || colours < 10000)) fail("the picture is empty");
		if (fr > 2 && ROT != 0 && ndd != 240 * 336) fail("the turned picture's writes");
		if (ROT == 0 && (ndd != 0 || fben)) fail("a turned picture where none is wanted");
		pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0; colours <= 0;
	end
end
`ifdef MISTER_DE25
always @(posedge dclk) begin dbusy <= ($urandom & 3) == 0; if (dwe && !dbusy && go) ndd <= ndd + 1; end
`else
always @(posedge dclk) if (dwe && go) ndd <= ndd + 1;
`endif

initial begin int k; reg [31:0] x;
	void'($value$plusargs("rot=%d", ROT)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD));
	x = 32'h1234567; for (int i = 0; i < SIZE; i++) begin x ^= x << 13; x ^= x >> 17; x ^= x << 5; img[i] = x[7:0]; end
	for (int i = 0; i < 32768; i++) shared[i] = 0;
	program_();
	while (!emu.board.initialized) @(posedge clk);
	repeat (2000) @(posedge clk);
	status(128'd1 | (128'(ROT) << 44));      // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1 || emu.status[45:44] != ROT) fail("the status words");
	load(8'd0, SIZE);
	k = 0; while (!emu.rom_loaded && k < 1000) begin @(posedge clk); k++; end
	if (!emu.rom_loaded || emu.load_error) begin fail("the ROM's download"); $finish; end
	if (BAD != 0) chip.mem[BAD] = ~chip.mem[BAD];
	for (int i = 0; i < 'h1B0000; i++) begin
		if ((i < 'h90000 || (i >= 'h1A0000 && i < 'h1B0000)) && i != BAD && chip.mem[i] !== {img[2*i], img[2*i+1]}) fail("a word of the image in the SDRAM");
		if (i != BAD) msig = (msig ^ {48'd0, chip.mem[i]}) * 64'h100000001b3 + (msig >> 47);
	end
	$display("SIG image %h", msig);
	for (int i = 0; i < 24; i++) file[i] = 0;                                               // the score table's entry: 100 bytes at 3FFD9C, 00 ... 95
	file[3] = 1; file[5] = 1; file[7] = 2; file[9] = 2; file[11] = 1; file[13] = 4;
	{file[17], file[18], file[19]} = 24'h3FFD9C; file[20] = 100; file[21] = 8'h00; file[22] = 8'h95;
	load(8'd3, 24);
	for (int i = 0; i < 2164; i++) file[i] = (i < 16) ? 8'd0 : 8'(i * 7 + (i >> 5));
	{file[0], file[1], file[2], file[3]} = "TJNV"; file[4] = 1; file[5] = 3; file[2064] = 8'h00; file[2163] = 8'h95;
	load(8'd4, 2164);
	k = 0; while (emu.persistence.state != 0 && k < 2000000) begin @(posedge clk); k++; end
	if (emu.persistence.state != 0 || emu.nv_error) fail("the saved EEPROM and scores");
	if (!emu.hs_configured) fail("the hiscore entry");
	status(128'(ROT) << 44);
	go = 1;
	while (fr < FRAMES) @(posedge clk);
	if (BAD == 0) begin
		if ({shared[0], shared[1]} < 200 || {shared[2], shared[3]} < 1000) fail("a CPU does not run");
		if ({shared[8], shared[9]} < 2) fail("no scan line interrupts");
		if ({shared['h20], shared['h21]} != 0) fail("an interrupt that has no source");
		if (shared['h18] < 16'h12 || shared['h18] > 16'hff) fail("no talk with the sound CPU");
		if (shared['h10][7:0] != file[16 + 8]) fail("the EEPROM's saved byte, read by the CPU");
		if (shared['h12] != {file[2064 + 4], file[2064 + 5]}) fail("the saved scores in video RAM, read by the CPU");
		if (loud < 1000) fail("no sound");
		if (emu.watchdog_expired || emu.score_error) fail("watchdog or score port");
		osd = 1; k = 0; while (!emu.nv_upload_request && k < 6000000) begin @(posedge clk); k++; end   // the OSD opens: the save file is put together
		if (!emu.nv_upload_request) fail("no save file");
		for (int i = 0; i < 2048; i++) if (emu.persistence.ep_shadow[i] !== (i == 1 ? 8'h5A : file[16 + i])) fail("the save file's EEPROM");
		for (int i = 0; i < 100; i++) if (emu.persistence.hs_shadow[i] !== file[2064 + i]) fail("the save file's scores");
	end
	$display("END rotation %0d: %0d clocks run, %0d waits, %0d+%0d loops, %0d answers, %0d reads, %0d refreshes, longest gap %0d ns, sound on %0d clocks, fault lamp %0d, sig %h %h",
		ROT, runclk, waits, {shared[0], shared[1]}, {shared[2], shared[3]}, shared['h18], chip.reads, chip.refreshes, chip.worst_ref / 1000, loud, faults, sig, asig);
	if (wrong + chip.errors == 0) $display("PASS thunderjaws_emu rotation %0d", ROT); else $display("FAIL thunderjaws_emu rotation %0d: %0d wrong, %0d chip errors", ROT, wrong, chip.errors);
	$finish;
end
endmodule
