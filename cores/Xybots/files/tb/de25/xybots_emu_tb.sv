// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/xybots_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, on the strict SDRAM chip and
// with made-up ROM data. Built twice, with MISTER_DE25 and without it: the signatures of the two running machines must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module pll(input wire refclk, rst, output wire outclk_0, outclk_1, output wire locked);
de25_pll_core p(.refclk(refclk), .rst(1'b0), .outclk_0(outclk_0), .outclk_1(outclk_1), .locked(locked));
endmodule
`endif
// 57.27 MHz twice, the second at the phase of de25/core_mhz or, for the DE10 text, of its own PLL.
// The clock enables' counter runs from power-up: the DE10 text locks two clocks later, as it lacks the two flops on the lock.
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, output reg locked);
localparam integer H = 8730;
integer n = 0;
initial begin outclk_0 = 0; locked = 0; forever begin #H outclk_0 = 1; n = n + 1; locked = n >= `LOCK; #H outclk_0 = 0; end end
`ifdef MISTER_DE25
initial begin outclk_1 = 0; #(H + `PHASE); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
`else
initial begin outclk_1 = 0; #(H + 13095); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
`endif
endmodule

module xybots_emu_tb;
localparam integer SIZE = 'h102200;
int unsigned FLIP = 0, FRAMES = 8, BAD = 0;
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
wire ctl_oe = emu.u_core.u_mem.u_sdram.dqoe_r;
assign DQ = (dqoe && !ctl_oe) ? dqo : 16'hzzzz;
`ifdef MISTER_DE25
xybots_sdram_model #(.DI(3000)) chip
`else
xybots_sdram_model #(.STRICT(0), .KEEP(1), .DI(3000)) chip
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
task automatic word(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); endtask
task automatic joy(input [31:0] v); @(posedge clk) io_en <= 1; repeat (3) @(posedge clk); word(16'h02); word(v[15:0]); word(v[31:16]); io_en <= 0; repeat (6) @(posedge clk); endtask
task automatic upload(input int n); logic [7:0] first;          // the save file read back, as Main does it
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); word(16'h55); word(16'h02); fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); word(16'h53); word(16'hAA); fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); word(16'h54);
	for (int i = 0; i < n; i++) begin word(16'h0); file[i] = bus[7:0]; end
	fp_en <= 0; repeat (6) @(posedge clk); fp_en <= 1; repeat (3) @(posedge clk); word(16'h53); word(16'h0); fp_en <= 0; repeat (6) @(posedge clk);
endtask
task automatic status(input [127:0] v);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i < 9; i++) begin io_d <= (i == 0) ? 16'h1e : v[(i-1)*16 +: 16]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask

// ---- the made-up ROM: noise, and a program for each of the two CPUs
int pc;
task automatic w(input [15:0] v); img[pc] = v[15:8]; img[pc+1] = v[7:0]; pc += 2; endtask
task automatic l(input [31:0] v); w(v[31:16]); w(v[15:0]); endtask
task automatic a(input [15:0] op, input [31:0] v); w(op); l(v); endtask                                             // op and a long
task automatic mw(input [15:0] v, input [31:0] to); w(16'h33FC); w(v); l(to); endtask                                // move.w #v,to
task automatic br(input [15:0] op, input int to); w(op); w(16'(to - pc)); endtask                                    // bra.w, dbra
task automatic s(input [23:0] v, input int n); for (int i = 0; i < n; i++) begin img[pc] = v[8*(n-1-i) +: 8]; pc++; end endtask
task automatic program_; int t;
	// main CPU: a handler for each interrupt, then palette, video RAM and EEPROM, then a loop over ROM with its banks, RAMs, inputs and sound
	pc = 0; l(32'h00802D00); l(32'h400); for (int i = 2; i < 64; i++) l(i == 25 ? 32'h300 : i == 26 ? 32'h320 : 32'h340);
	pc = 'h300; a(16'h33C0, 32'h806B00); a(16'h52B9, 32'h801010); w(16'h4E73);                                       // level 1: the picture's
	pc = 'h320; a(16'h3C39, 32'h806000); a(16'h33C6, 32'h801030); w(16'h5246); a(16'h33C6, 32'h806900); w(16'h4E73); // level 2: sound's answer
	pc = 'h340; a(16'h52B9, 32'h801040); w(16'h4E73);                                                                // any other: counted, none may come
	pc = 'h400; w(16'h46FC); w(16'h2700); a(16'h33C0, 32'h806A00);
	a(16'h41F9, 32'h804000); w(16'h323C); w(16'h01FF); a(16'h203C, 32'h3A7C5E11);
	t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); br(16'h51C9, t);                                                 // palette
	a(16'h41F9, 32'h800000); w(16'h323C); w(16'h0FFF);
	t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); br(16'h51C9, t);                                                 // video RAM, all of it
	a(16'h41F9, 32'h801000); w(16'h323C); w(16'h00FF); w(16'h7000); t = pc; w(16'h20C0); br(16'h51C9, t);            // the counters: 0
	a(16'h33C0, 32'h806800); mw(16'h005A, 32'h805002); a(16'h33C0, 32'h806800);                                      // EEPROM: one byte; unlocked again
	mw(16'h0011, 32'h806900);                                                                                        // sound gets a command
	w(16'h46FC); w(16'h2000);
	t = pc; a(16'h52B9, 32'h801000); a(16'h33C0, 32'h806A00);
	a(16'h0684, 32'h1236); a(16'h0284, 32'h3FFFE); w(16'h2244); w(16'hD651); a(16'hD679, 32'h801006); a(16'h33C3, 32'h801008);
	a(16'h0685, 32'h2346); a(16'h0285, 32'h0FFE); w(16'h2045); a(16'hD1FC, 32'h803000); w(16'h3083); w(16'hD650);   // a word of video RAM, there and back
	w(16'h2045); a(16'hD1FC, 32'h804000); w(16'hD650); w(16'h3083);                                                  // and one of the palette
	a(16'h33C0, 32'h806900 + 32'h300);                                                                               // the stub at 806C00: nothing
	a(16'h3E39, 32'h805010); a(16'h33C7, 32'h801024); a(16'h3E39, 32'h805002); a(16'h33C7, 32'h801020);
	a(16'h3E39, 32'h806100); a(16'h33C7, 32'h801028); a(16'hD679, 32'h806200);
	br(16'h6000, t);
	// sound CPU: YM2151 registers from ROM noise; the NMI answers the main CPU, the IRQ counts
	pc = 'h30000 + 'hFFFA; s(24'h80F000, 3); s(24'hF0A0F0, 3); pc = 'h30000 + 'hF000;
	s(24'h78A2FF, 3); s(24'h9A, 1); s(24'hA901, 2); s(24'h8D042A, 3); s(24'hA9FF, 2); s(24'h8D062A, 3); s(24'hA200, 2); s(24'h58, 1);
	t = pc; s(24'h8E0020, 3); s(24'hBD0040, 3); s(24'h8D0120, 3); s(24'hA010, 2); s(24'h88D0FD, 3); s(24'hE8, 1); s(24'hD000 | 24'(8'(t - pc - 2)), 2);
	s(24'hA908, 2); s(24'h8D0020, 3); s(24'hA978, 2); s(24'h8D0120, 3); s(24'hEE1000, 3);
	s(24'hAD0428, 3); s(24'h4C0000 | {8'd0, t[7:0], t[15:8]}, 3);
	pc = 'h30000 + 'hF080; s(24'h48, 1); s(24'hAD0228, 3); s(24'h8D022A, 3); s(24'h6840, 2);
	pc = 'h30000 + 'hF0A0; s(24'h48, 1); s(24'hAD0628, 3); s(24'hE611, 2); s(24'h6840, 2);
	img['h30000 + 'h4014] = 8'h30;                                                                                   // no YM timer interrupt: none acknowledges it
endtask

// ---- the running machine, signed on every clk_sys from the moment the CPUs may go
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, msig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0, colours = 0, late = 0, irqs = 0; reg vs_q = 0, de_q = 0, go = 0;
reg [23:0] rgb_q = 0;
`define G emu.u_core
wire [255:0] now = {`G.cpu_a, `G.cpu_dout, `G.cpu_as, `G.cpu_rw, `G.cpu_dtack, `G.ipl, `G.cpu_as ? `G.cpu_din : 16'd0, `G.u_jsa.cpu_a, `G.u_jsa.cpu_do, `G.u_jsa.cpu_rwn, `G.u_jsa.cpu_di,
	`G.u_mem.sd_req, `G.u_mem.sd_ready, `G.u_mem.sd_addr, `G.mo_valid, `G.pf_valid, `G.mo_valid ? `G.mo_data : 32'd0, `G.scram_d,
	emu.ce_pix, emu.core_hs, emu.core_vs, emu.core_hb, emu.core_vb, emu.core_r, emu.core_g, emu.core_b, `G.paused, `G.pf_late, `G.mo_fetch_late};
wire [15:0] ram_a = {`G.u_main.u_vram.a_addr, 3'd0};
reg [15:0] shared [0:8191];
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2} ^ {now[255:192] << 3}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);     // the core's outputs, after all its video modules
	if (al != 0) loud <= loud + 1;
	if (`G.pf_late || `G.mo_fetch_late) late <= late + 1;
	if (`G.u_jsa.cpu_irq) irqs <= irqs + 1;
	if (`G.u_main.vram_we_hi) shared[ram_a[15:3]][15:8] <= `G.u_main.u_vram.a_din[15:8];
	if (`G.u_main.vram_we_lo) shared[ram_a[15:3]][7:0]  <= `G.u_main.u_vram.a_din[7:0];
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
		if (fr > 4 && (nonblack < 20000 || colours < 10000)) fail("the picture is empty");
		if (fr > 3 && FLIP != 0 && ndd != 240 * 336) fail("the flipped picture's writes");
		if (FLIP == 0 && (ndd != 0 || fben)) fail("a flipped picture where none is wanted");
		pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0; colours <= 0;
	end
end
`ifdef MISTER_DE25
always @(posedge dclk) begin dbusy <= ($urandom & 3) == 0; if (dwe && !dbusy && go) ndd <= ndd + 1; end
`else
always @(posedge dclk) if (dwe && go) ndd <= ndd + 1;
`endif
`define W(x) shared[(x) >> 1]                      // the word at 800000 + x

initial begin int k; reg [31:0] x; reg [7:0] saved [0:511];
	void'($value$plusargs("flip=%d", FLIP)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD));
	x = 32'h1234567; for (int i = 0; i < SIZE; i++) begin x ^= x << 13; x ^= x >> 17; x ^= x << 5; img[i] = x[7:0]; end
	for (int i = 0; i < 8192; i++) shared[i] = 0;
	for (int i = 'h102000; i < SIZE; i++) img[i] = 8'hFF;
	program_();
	if (BAD != 0) img[BAD] = ~img[BAD];
	while (!`G.u_mem.u_sdram.ready) @(posedge clk);
	repeat (2000) @(posedge clk);
	status(128'd1 | (128'(FLIP) << 4));      // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1 || emu.status[4] != FLIP[0]) fail("the status words");
	load(8'd0, SIZE);
	k = 0; while (!`G.rom_loaded && k < 1000) begin @(posedge clk); k++; end
	if (!`G.rom_loaded) begin fail("the ROM's download"); $finish; end
	for (int i = 0; i < 'h60000; i++) begin
		if (chip.mem[i] !== {img['h40000 + 2*i + 1], img['h40000 + 2*i]}) fail("a word of the image in the SDRAM");
		msig = (msig ^ {48'd0, chip.mem[i]}) * 64'h100000001b3 + (msig >> 47);
	end
	for (int i = 0; i < 'h18000; i++) if ({`G.u_mem.u_prog.mem_hi[i], `G.u_mem.u_prog.mem_lo[i]} !== {img[2*i], img[2*i+1]}) fail("a word of the program");
	for (int i = 0; i < 'h10000; i++) if (`G.u_jsa.u_bus.u_mem.rom[i] !== img['h30000 + i]) fail("a byte of the sound program");
	for (int i = 0; i < 'h2000; i++) if (`G.u_mem.char_rom[i] !== img['h100000 + i]) fail("a byte of the characters");
	$display("SIG image %h", msig);
	for (int i = 0; i < 512; i++) begin file[i] = 8'(i * 7 + (i >> 5) + 1); saved[i] = file[i]; end
	load(8'd2, 512);
	status(128'(FLIP) << 4);
	go = 1;
	while (fr < FRAMES / 2) @(posedge clk);
	joy(32'h0111);                             // right, fire, coin
	while (fr < FRAMES) @(posedge clk);
	if (BAD == 0) begin
		if ({`W('h1000), `W('h1002)} < 300) fail("the main CPU does not run");
		if ({`W('h1010), `W('h1012)} < 2) fail("no interrupts from the picture");
		if ({`W('h1040), `W('h1042)} != 0) fail("an interrupt that has no source");
		if (`W('h1030) < 16'hFF12) fail("no talk with the sound CPU");
		if (irqs < 100) fail("no periodic interrupt of the sound CPU");
		if (`W('h1024) != {8'hFF, saved[8]} && `W('h1024) != 16'hFFFF) fail("the EEPROM's saved byte, read by the CPU");
		if (`W('h1028) != 16'hEDFF) fail("the control panel, read by the CPU");
		if (loud < 1000) fail("no sound");
		if (late != 0) fail("a tile that came too late");
		osd = 1; k = 0; while (!`G.paused && k < 2000000) begin @(posedge clk); k++; end   // the OSD opens: the machine stands from the next picture on
		if (!`G.paused) fail("no pause");
		repeat (300000) @(posedge clk);
		upload(512); saved[1] = 8'h5A;
		for (int i = 0; i < 512; i++) if (file[i] !== saved[i]) begin fail("a byte of the save file read back"); end
	end
	$display("END flip %0d: %0d clocks run, %0d waits, %0d loops, %0d+%0d interrupts, last answer %h, %0d reads, %0d refreshes, longest gap %0d ns, sound on %0d clocks, sig %h %h",
		FLIP, runclk, waits, {`W('h1000), `W('h1002)}, {`W('h1010), `W('h1012)}, irqs, `W('h1030), chip.reads, chip.refreshes, chip.worst_ref / 1000, loud, sig, asig);
	if (wrong + chip.errors == 0) $display("PASS xybots_emu flip %0d", FLIP); else $display("FAIL xybots_emu flip %0d: %0d wrong, %0d chip errors", FLIP, wrong, chip.errors);
	$finish;
end
endmodule
