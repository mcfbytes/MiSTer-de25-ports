// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/steel_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, the ROM image copied from the DDR,
// the strict SDRAM chip and made-up ROM data. Built twice, with MISTER_DE25 and without it: the signatures must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module steel_pll(input wire refclk, output wire clk, ram_clk, locked);
de25_pll_core p(.refclk(refclk), .rst(1'b0), .outclk_0(clk), .outclk_1(ram_clk), .locked(locked));
endmodule
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
`endif
// 45.6 MHz twice, the second at the phase of de25/core_mhz. The DE10 text locks 38 clocks later: it lacks the two flops
// on the lock, and its start-up is 36 clocks shorter (two refreshes, not eight).
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, output reg locked);
localparam integer H = 10965;
integer n = 0;
initial begin outclk_0 = 0; locked = 0; forever begin #H outclk_0 = 1; n = n + 1; locked = n >= `LOCK; #H outclk_0 = 0; end end
initial begin outclk_1 = 0; #(H + `PHASE); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
endmodule

module steel_emu_tb;
localparam integer FULL = 'h680000;
int SIZE = `IMAGE;                         // what the loader takes; the rest of the chip is filled by hand
int unsigned ROT = 0, FRAMES = 8, BAD = 0;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1, osd = 0; initial begin #400000 rst = 0; end
wire [12:0] A; wire [1:0] BA; wire ML, MH, CS, WE, RAS, CAS, CK, CKE; wire [15:0] DQ, dqo; wire dqoe;
wire vclk, hs, vs, de, cep, fben, dclk, dwe; wire [7:0] r, g, b, dbe; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi; reg dbusy = 0, dready = 0; wire drd; reg [63:0] ddo = 0;
wire [383:0] bus;
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(1'b0), .PLL_REFRST(1'b0),
`endif
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(osd), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(ddo), .DDRAM_DOUT_READY(dready), .DDRAM_WE(dwe), .DDRAM_RD(drd),
	.SDRAM_CLK(CK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_nCS(CS), .SDRAM_nCAS(CAS),
	.SDRAM_nRAS(RAS), .SDRAM_nWE(WE));
wire ctl_oe = emu.sdram_drive;
assign DQ = (dqoe && !ctl_oe) ? dqo : 16'hzzzz;
`ifdef MISTER_DE25
steel_sdram_model #(.DI(3000)) chip
`else
steel_sdram_model #(.STRICT(0), .KEEP(1), .DI(3000)) chip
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
wire [127:0] OPT = (ROT == 0) ? 128'd0 : (128'd1 << 15) | (128'd1 << 43) | (128'd1 << 20);     // run 1: turned, turbo and flipped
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
reg [7:0] img [0:FULL-1], file [0:255];
task automatic load(input [7:0] ix, input int size); int n;
	fw[0] = 16'h55; fw[1] = {8'd0, ix}; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {8'd0, file[p+i]};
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
reg [7:0] got [0:255];

// ---- the made-up ROM: noise, and a program for each of the three CPUs
int pc, br_at;
task automatic w(input [15:0] v); img[pc] = v[15:8]; img[pc+1] = v[7:0]; pc += 2; endtask
task automatic l(input [31:0] v); w(v[31:16]); w(v[15:0]); endtask
task automatic a(input [15:0] op, input [31:0] v); w(op); l(v); endtask                                             // op and a long
task automatic mb(input [7:0] v, input [31:0] to); w(16'h13FC); w({8'd0, v}); l(to); endtask                         // move.b #v,to
task automatic mw(input [15:0] v, input [31:0] to); w(16'h33FC); w(v); l(to); endtask                                // move.w #v,to
task automatic br(input [15:0] op, input int to); w(op); w(16'(to - pc)); endtask                                    // bra.w, dbra
task automatic program_; int t;
	pc = 0; l(32'h0011FFF0); l(32'h400); for (int i = 2; i < 64; i++) l(i == 28 ? 32'h300 : 32'h340);
	pc = 'h300; a(16'h52B9, 32'h11F010); w(16'h4E73);                                       // level 4: the frame
	pc = 'h340; a(16'h52B9, 32'h11F040); w(16'h4E73);                                       // any other: counted, none may come
	pc = 'h400; w(16'h46FC); w(16'h2700);
	a(16'h41F9, 32'h100000); w(16'h323C); w(16'h2FFF); a(16'h203C, 32'h3A7C5E11);
	t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); br(16'h51C9, t);                        // tile maps, palette and sprites
	mb(8'h11, 32'h10F000); mb(8'h22, 32'h10F032);                                           // the score table's first and last byte
	w(16'h46FC); w(16'h2000);
	t = pc; a(16'h52B9, 32'h11F000);
	a(16'h0684, 32'h1236); a(16'h0284, 32'h7FFFE); w(16'h2244); w(16'hD651); a(16'h33C3, 32'h11F008);   // ROM
	a(16'h0685, 32'h2346); a(16'h0285, 32'hBFFE); w(16'h2045); a(16'hD1FC, 32'h100000); w(16'h3083); w(16'hD650);   // tile maps, there and back
	a(16'hD679, 32'h400000); a(16'hD679, 32'h400002); a(16'hD679, 32'h410000);
	a(16'h3E39, 32'h10F004); a(16'h33C7, 32'h11F024);
	a(16'h0839, 32'h00050011); w(16'hF003); br(16'h6600, pc + 2); br_at = pc;               // btst #5,11F003: now and then
	mw(16'h0001, 32'h40001E); mw(16'h0001, 32'h40001E); mb(8'h81, 32'h410001); mb(8'h10, 32'h410001);   // sprites copied, a sample played
	img[br_at-2] = 8'((pc - br_at + 2) >> 8); img[br_at-1] = 8'(pc - br_at + 2);
	br(16'h6000, t);
	for (int i = 1; i < 8; i++) for (int k = 0; k < 8; k++) rom8('h600000 + 8*i + k, k == 1 ? 8'(4*i) : k == 4 ? 8'(4*i + 3) : 8'd0);   // the samples' table
endtask
task automatic rom8(input int at, input [7:0] v); img[at] = v; endtask

// without this board's queue the DE10 text's turned picture loses what the bench's DDR port does not take: its writes are not judged
`ifdef MISTER_DE25
localparam QUEUE = 1;
`else
localparam QUEUE = 0;
`endif

// ---- the running machine, signed on every clk_sys from the moment the CPUs may go
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, msig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0, colours = 0, faults = 0; reg vs_q = 0, de_q = 0, go = 0;
reg [23:0] rgb_q = 0;
reg [15:0] shared [0:32767];
`define B emu.board.game.board
`define C emu.board.game.board.chips
wire [191:0] now = {`B.mem_addr, `B.mem_wdata, `B.mem_valid, `B.mem_write, `B.mem_ready, `B.debug_mem_rdata, `C.address, `C.asn, `C.irq, `C.oki_addr,
	emu.board.memory.storage.backend.request, emu.board.memory.storage.backend.acknowledged, emu.board.memory.storage.backend.address, emu.ce_pixel, emu.hs, emu.vs,
	emu.hblank, emu.vblank, emu.rgb, emu.board.score_write, emu.board.external_pause, emu.storage_error, emu.nv_error, emu.board.sprite_busy};
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);     // the core's outputs, after all its video modules
	if (al != 0) loud <= loud + 1;
	if (emu.board.missed_lines != 0) faults <= emu.board.missed_lines;
	if (`B.memory.write_ram && `B.memory.write_addr[23:12] == 12'h11F) begin
		if (`B.memory.write_lanes[1]) shared[`B.memory.write_addr[11:1]][15:8] <= `B.memory.write_data[15:8];
		if (`B.memory.write_lanes[0]) shared[`B.memory.write_addr[11:1]][7:0] <= `B.memory.write_data[7:0];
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
		if (fr > 1 && (lines != 240 || pix != 240 * 366)) fail("the picture's size");
		if (fr > 4 && (nonblack < 20000 || colours < 10000)) fail("the picture is empty");
		if (fr > 6 && QUEUE && ROT != 0 && ndd != 240 * 366) fail("the turned picture's writes");
		if (ROT == 0 && (ndd != 0 || fben)) fail("a turned picture where none is wanted");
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
// where a byte of the image lies in the SDRAM (rtl/steel_rom_scatter.sv, written again)
function automatic int place(input int s);
	if (s >= 'h100000 && s < 'h280000) return (s & ~127) | ((s & 'h3c) << 1) | ((s >> 4) & 4) | (s & 3);
	if (s >= 'h400000 && s < 'h500000) return 'h400000 | ((s & 'h3ffe0) << 2) | ((s & 15) << 3) | (((s >> 18) & 3) << 1) | ((s >> 4) & 1 ^ 1);
	return s;
endfunction

initial begin int k; reg [31:0] x;
	void'($value$plusargs("rot=%d", ROT)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD));
	x = 32'h1234567; for (int i = 0; i < FULL; i++) begin x ^= x << 13; x ^= x >> 17; x ^= x << 5; img[i] = x[7:0]; end
	for (int i = 0; i < 32768; i++) shared[i] = 0;
	program_();
	while (!emu.board.memory.storage.backend.chip_initialized) @(posedge clk);
	repeat (2000) @(posedge clk);
	status(128'd1 | OPT);                                                     // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	file[0] = 8'h00; load(8'd1, 1);
	load_ddr(SIZE);
	k = 0; while (!emu.image_valid && k < 100000) begin @(posedge clk); k++; end
	if (!emu.image_valid || emu.storage_error || emu.ddr_rom.active) begin fail("the ROM's load"); $finish; end
	for (int i = 0; i < SIZE; i++) if ((place(i) & 1) == 0 ? chip.mem[place(i) >> 1][7:0] !== img[i] : chip.mem[place(i) >> 1][15:8] !== img[i]) fail("a byte of the image in the SDRAM");
	for (int i = SIZE; i < FULL; i++) if ((place(i) & 1) == 0) chip.mem[place(i) >> 1][7:0] = img[i]; else chip.mem[place(i) >> 1][15:8] = img[i];
	if (BAD != 0) chip.mem[BAD] = ~chip.mem[BAD];
	for (int i = 0; i < 180; i++) file[i] = 8'(i * 7 + (i >> 5));             // the save file: 128 bytes of EEPROM, a flag, 51 of scores
	file[128] = 1; file[129] = 8'h11; file[179] = 8'h22;
	load(8'd2, 180);
	k = 0; while (emu.board.persist_hold && k < 2000000) begin @(posedge clk); k++; end
	if (emu.board.persist_hold || emu.nv_error) fail("the saved EEPROM and scores");
	for (int i = 0; i < 64; i++) if (`C.eeprom.u_ram.mem[i] !== {file[2*i], file[2*i+1]}) fail("a word of the EEPROM");
	for (int i = 180; i < 204; i++) file[i] = 0;
	begin reg [7:0] c [0:23]; for (int i = 0; i < 24; i++) c[i] = 0;          // the score table's entry: 51 bytes at 10F000, 11 ... 22
		c[3] = 8'h40; c[5] = 8'hff; c[7] = 2; c[9] = 2; c[11] = 1; c[13] = 8'h11; c[14] = 4; {c[17], c[18], c[19]} = 24'h10F000; c[20] = 51; c[21] = 8'h11; c[22] = 8'h22;
		for (int i = 0; i < 24; i++) begin got[i] = file[i]; file[i] = c[i]; end
		load(8'd3, 24);
		for (int i = 0; i < 24; i++) file[i] = got[i];
	end
	if (!emu.board.hs_configured) fail("the hiscore entry");
	begin reg [7:0] c; c = file[0]; file[0] = 8'd1; load(8'd5, 1); file[0] = c; end   // the MRA's last part lets the core go
	if (emu.boot_hold) fail("the start");
	status(OPT);
	go = 1;
	while (fr < FRAMES) @(posedge clk);
	if (BAD == 0) begin
		if ({shared['h0], shared['h1]} < 1000) fail("the CPU does not run");
		if ({shared['h8], shared['h9]} < 3) fail("no frame interrupts");
		if ({shared['h20], shared['h21]} != 0) fail("an interrupt that has no source");
		if (shared['h12] != {file[133], file[134]}) fail("the saved scores in work RAM, read by the CPU");
		if (loud < 1000) fail("no sound");
		if (emu.board.missed_lines != 0) fail("a line was not drawn in time");
		if (emu.storage_error || emu.nv_error) fail("the storage lamp");
		save(8'd2, 180);
		for (int i = 0; i < 180; i++) if (got[i] !== file[i]) fail("a byte of the save file read back");
	end
	$display("END run %0d: %0d clocks run, %0d waits, %0d loops, %0d interrupts, %0d reads, %0d refreshes, longest gap %0d ns, sound on %0d clocks, sig %h %h",
		ROT, runclk, waits, {shared['h0], shared['h1]}, {shared['h8], shared['h9]}, chip.reads, chip.refreshes, chip.worst_ref / 1000, loud, sig, asig);
	if (wrong + chip.errors == 0) $display("PASS steel_emu run %0d", ROT); else $display("FAIL steel_emu run %0d: %0d wrong, %0d chip errors", ROT, wrong, chip.errors);
	$finish;
end
endmodule
