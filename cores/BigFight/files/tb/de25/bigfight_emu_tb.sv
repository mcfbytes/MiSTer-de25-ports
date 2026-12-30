// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/bigfight_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, the strict SDRAM chip and made-up ROM
// data. Built twice, with MISTER_DE25 and without it: the signatures must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module bigfight_pll(input wire refclk, rst, output wire outclk_0, locked);
de25_pll_core p(.refclk(refclk), .rst(1'b0), .outclk_0(outclk_0), .outclk_1(), .outclk_2(), .locked(locked));
endmodule
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
`endif
// 50 MHz three times, at the phases of de25/core_mhz. LOCK: the DE10 text's start-up is 5140 clocks shorter, so its lock comes as much later.
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, outclk_2, output reg locked);
localparam integer H = 10000;
integer n = 0;
initial begin outclk_0 = 0; locked = 0; forever begin #H outclk_0 = 1; n = n + 1; locked = n >= `LOCK; #H outclk_0 = 0; end end
initial begin outclk_1 = 0; #(H + `PHASE); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
initial begin outclk_2 = 0; #(H + `CAP); forever begin outclk_2 = 1; #H outclk_2 = 0; #H; end end
endmodule

module bigfight_emu_tb;
localparam integer FULL = 'h800000;
int SIZE = 'h10000;                        // how much of the image goes through the loader; the rest of the chip is filled by hand
int unsigned ROT = 0, FRAMES = 8, BAD = 0, NOWAIT = 0;
reg vbl = 0; reg clk50 = 0; always #10000 clk50 = ~clk50;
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
	.FB_EN(fben), .FB_VBL(vbl), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(ddo), .DDRAM_DOUT_READY(dready), .DDRAM_WE(dwe), .DDRAM_RD(drd),
	.SDRAM_CLK(CK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_nCS(CS), .SDRAM_nCAS(CAS),
	.SDRAM_nRAS(RAS), .SDRAM_nWE(WE));
wire ctl_oe = emu.memory.sdram_i.dq_oe;    // the DE10 text's copy has the same register (bigfight_emu.sh)
assign DQ = (dqoe && !ctl_oe) ? dqo : 16'hzzzz;
`ifdef MISTER_DE25
bigfight_sdram_model #(.DI(3000)) chip
`else
bigfight_sdram_model #(.STRICT(0), .KEEP(1), .DI(3000)) chip
`endif
	(.clk_pin(CK), .cke(CKE), .cs_n(CS), .ras_n(RAS), .cas_n(CAS), .we_n(WE), .ba(BA), .a(A), .dqm({MH, ML}), .dq_i(DQ), .dq_i_oe(ctl_oe), .dq_o(dqo), .dq_o_oe(dqoe));

// ---- the link: the download player's frames, and the status words straight on the bus
wire clk = emu.clk_sys;
reg w_v = 0, w_head = 0; reg [31:0] w_d = 0; wire a_go, own, hold, strobe; wire [3:0] sel; wire [15:0] din;
reg io_en = 0, io_st = 0, fp_en = 0; reg [15:0] io_d = 0;
hps_ocram_fplay #(.GAP(`GAP)) player(.clk_sys(clk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37] && NOWAIT == 0), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));
assign bus[31:16] = own ? din : io_d;
assign bus[33] = own ? strobe : io_st;
assign bus[34] = own ? sel[0] : io_en;
assign bus[35] = own ? sel[1] : fp_en;
assign bus[45:38] = 0;
assign bus[94:46] = 0;
int unsigned wrong = 0, waits = 0;
wire [127:0] OPT = (ROT == 0) ? 128'd0 : (128'd1 << 18) | (128'd1 << 3);     // run 1: turned, with HQ2x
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
reg [7:0] img [0:FULL-1], file [0:255], got [0:255];
task automatic load(input [7:0] ix, input int size, input image); int n;                 // 16 bits a word, as WIDE=1 has them
	fw[0] = 16'h55; fw[1] = {8'd0, ix}; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += 2*n) begin
		n = (size - p > 512) ? 256 : (size - p + 1) / 2;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = image ? {img[p+2*i+1], img[p+2*i]} : {file[p+2*i+1], file[p+2*i]};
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

task automatic fp(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); while (bus[37]) @(posedge clk); repeat (2) @(posedge clk); endtask
task automatic save(input [7:0] ix, input int size);                                     // the save file read back into got
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); fp(16'h55); fp({8'd0, ix}); fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h53); fp(16'h00AA); fp_en <= 0; repeat (6) @(posedge clk); while (bus[37]) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h54);
	for (int i = 0; i < size; i += 2) begin fp(16'h0); {got[i+1], got[i]} = bus[15:0]; end
	fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h53); fp(16'h0000); fp_en <= 0; repeat (6) @(posedge clk);
endtask
// ---- the made-up ROM: noise, and a program for each of the three CPUs. pc: the image's address, org: the CPU's for the same byte less pc
int pc, org;
task automatic w(input [15:0] v); img[pc] = v[15:8]; img[pc+1] = v[7:0]; pc += 2; endtask
task automatic l(input [31:0] v); w(v[31:16]); w(v[15:0]); endtask
task automatic a(input [15:0] op, input [31:0] v); w(op); l(v); endtask                                             // op and a long
task automatic mb(input [7:0] v, input [31:0] to); w(16'h13FC); w({8'd0, v}); l(to); endtask                         // move.b #v,to
task automatic mw(input [15:0] v, input [31:0] to); w(16'h33FC); w(v); l(to); endtask                                // move.w #v,to
task automatic br(input [15:0] op, input int to); w(op); w(16'(to - pc)); endtask                                    // bra.w, bne.w, dbra
task automatic fill(input [31:0] at, input int longs, input [31:0] mask); int t;                                                      // d0 goes on from fill to fill
	a(16'h41F9, at); w(16'h323C); w(16'(longs - 1)); t = pc; w(16'h2400); a(16'h0282, mask); w(16'h20C2); a(16'h0680, 32'h12573691); br(16'h51C9, t);
endtask
task automatic start_(input int at, input int cpu); int t;                                                          // vectors, interrupts, the stack
	pc = at; org = cpu - at; l(32'hFFF0); l(cpu + 'h400); for (int i = 2; i < 64; i++) l(cpu + (i == 29 ? 'h300 : 'h340));
	pc = at + 'h300; a(16'h52B9, 32'hF010); w(16'h4E73);                                    // level 5: the frame
	pc = at + 'h340; a(16'h52B9, 32'hF040); w(16'h4E73);                                    // any other: counted, none may come
	pc = at + 'h400; w(16'h46FC); w(16'h2700); a(16'h203C, 32'h3A7C5E11 + cpu);
endtask
task automatic program_; int t;
	start_('h500000, 'h200000);
	mb(8'h2E, 32'h22E1);                                                                    // the score table's last byte; its first is 0
	fill(32'h080000, 4096, 32'h303F303F); fill(32'h090000, 4096, 32'h303F303F); fill(32'h0CA000, 128, 0);        // few tiles: noise would beat the caches, and the lines come late
	mw(16'h0001, 32'h0A6000); mw(16'h1234, 32'h0A4000);
	w(16'h46FC); w(16'h2000);
	t = pc; a(16'h52B9, 32'hF000);
	a(16'h0684, 32'h1236); a(16'h0284, 32'h1FFFFE); w(16'h2244); a(16'hD3FC, 32'h200000); w(16'hD651); a(16'h33C3, 32'hF008);   // ROM
	a(16'h0685, 32'h2346); a(16'h0285, 32'h1FFFE); w(16'h2045); a(16'hD1FC, 32'h080000); w(16'h0243); w(16'h303F); w(16'h3083); w(16'hD650);  // tile maps, there and back
	a(16'hD679, 32'h04F002); a(16'hD679, 32'h0B9002);                                       // the other CPU's counter, an input
	a(16'h3E39, 32'h22AC); a(16'h33C7, 32'hF024);                                           // the restored scores
	w(16'h0839); w(16'h0004); l(32'hF003); br(16'h6600, pc + 12); mb(8'h01, 32'h0B8000);   // btst #4,F003: a sound now and then
	br(16'h6000, t);
	start_('h700000, 'h100000);
	fill(32'h0D0000, 4096, '1);
	for (int i = 0; i < 8; i++) for (int b = 0; b < 2; b++) begin int s; s = 'h0C0000 + 'h2000 * b + 12 * i;                       // eight sprites in both lists
		mw(16'(4 * i), s); mw(16'({i[0], i[1], 3'd0, 3'(i), 3'd0}) | 16'(i << 3), s + 2); mw(16'(16 + 36 * i), s + 4); mw(16'(20 + 24 * i), s + 6); mw(16'(i[0] ? 'h60 : 'h80), s + 8);
		mw(16'(i == 5 ? 8 : 0), s + 10); end
	mw(16'hFFFF, 32'h0C0060); mw(16'hFFFF, 32'h0C2060);
	w(16'h46FC); w(16'h2000);
	t = pc; a(16'h52B9, 32'hF000);
	a(16'h0684, 32'h1236); a(16'h0284, 32'hFFFFE); w(16'h2244); a(16'hD3FC, 32'h100000); w(16'hD651); a(16'h33C3, 32'hF008);
	a(16'h0685, 32'h2346); a(16'h0285, 32'h3FFE); w(16'h2045); a(16'hD1FC, 32'h0D0000); w(16'h3083); w(16'hD650);
	br(16'h6000, t);
	pc = 'h080000; z(64'hF331E0FFC3000100, 7);                                              // di; ld sp,FFE0; jp 0100
	pc = 'h080066; z(64'hF53AFCFFE607F681, 8); z(64'h32F4FF3E1032F4FF, 8); z(64'hF1ED450000000000, 3);     // NMI: a sample for the command
	pc = 'h080100; z(64'h2100020611000000, 5); z(64'h7E2332F0FF7E2332, 8); z(64'hF1FF10F400000000, 4);     // 17 pairs from 0200 to the YM2151
	z(64'h2100E0343A00E032, 8); z(64'h01E018F700000000, 4);                                 // then count in its RAM
	pc = 'h080200; foreach (ym[i]) begin img[pc] = ym[i]; pc++; end
	for (int i = 1; i < 128; i++) for (int k = 0; k < 8; k++) img['h090000 + 8*i + k] = k == 1 ? 8'(4*(i & 7) + 4) : k == 4 ? 8'(4*(i & 7) + 7) : 8'd0;  // the samples' table
endtask
task automatic z(input [63:0] v, input int n); for (int i = 0; i < n; i++) begin img[pc] = v[8*(7-i) +: 8]; pc++; end endtask
// register and value: channel 0 on both sides, four plain operators, key on
reg [7:0] ym [0:33] = '{8'h20, 8'hC7, 8'h28, 8'h4A, 8'h30, 8'h00, 8'h38, 8'h00, 8'h60, 8'h00, 8'h68, 8'h00, 8'h70, 8'h00, 8'h78, 8'h00,
	8'h80, 8'h1F, 8'h88, 8'h1F, 8'h90, 8'h1F, 8'h98, 8'h1F, 8'hE0, 8'h0F, 8'hE8, 8'h0F, 8'hF0, 8'h0F, 8'hF8, 8'h0F, 8'h08, 8'h78};

// ---- the running machine, signed on every clk_sys from the moment the CPUs may go
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0, colours = 0, sounds = 0, lates = 0; reg vs_q = 0, de_q = 0, go = 0;
reg [23:0] rgb_q = 0;
reg [15:0] shared [0:32767], other [0:32767];   // what each CPU wrote into its own 64 KB
`define G emu.game.game_i
`define R emu.game.game_i.u_machine.u_machine
wire [191:0] now = {`R.mem_address, `R.mem_din, `R.mem_dout, `R.mem_valid, `R.mem_ready, `R.mem_wr, `R.mem_cpu, `R.mem_uds_n, `R.mem_lds_n,
	`R.oki_rom_addr_o, `R.audio_rom_addr_o, emu.memory.backend_req_valid, emu.memory.backend_req_ready, emu.memory.backend_rsp_valid, emu.memory.backend_req_address,
	emu.video_ce, emu.video_hblank, emu.video_vblank, emu.rgb, emu.score_write, emu.pause_ack, emu.game_deadline, emu.game_fault};
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);     // the core's outputs, after all its video modules
	if (al != 0) loud <= loud + 1;
	if (emu.game_deadline) lates <= lates + 1;
	if (`R.sound_command_strobe) sounds <= sounds + 1;
	if (`R.mem_req && `R.mem_wr && `R.mem_address[23:16] == 0) begin
		if (!`R.mem_uds_n) begin if (`R.mem_cpu) other[`R.mem_address[15:1]][15:8] <= `R.mem_din[15:8]; else shared[`R.mem_address[15:1]][15:8] <= `R.mem_din[15:8]; end
		if (!`R.mem_lds_n) begin if (`R.mem_cpu) other[`R.mem_address[15:1]][7:0] <= `R.mem_din[7:0]; else shared[`R.mem_address[15:1]][7:0] <= `R.mem_din[7:0]; end
	end
	if (runclk % 200000 == 0) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
end
always @(posedge clk) if (bus[37]) waits <= waits + 1;
wire [31:0] SC = (ROT == 0) ? 1 : 2;          // HQ2x doubles both ways
always @(posedge vclk) if (cep && go) begin
	vs_q <= vs; de_q <= de; rgb_q <= {r, g, b};
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) nonblack <= nonblack + 1; if ({r, g, b} != rgb_q) colours <= colours + 1; end
	if (de && !de_q) lines <= lines + 1;
	if (vs && !vs_q) begin
		fr <= fr + 1;
		$display("PIC frame %0d: %0d lines, %0d pixels, %0d not black, %0d changes, %0d DDR writes", fr, lines, pix, nonblack, colours, ndd);
		if (fr > 1 && (lines != 240 * SC || pix != 320 * 240 * SC * SC)) fail("the picture's size");
		if (fr > 5 && (nonblack < 20000 || colours < 10000)) fail("the picture is empty");
		if (fr > 5 && ROT != 0 && (ndd != 320 * 240 * 4 || !fben)) fail("the turned picture's writes");
		if (ROT == 0 && (ndd != 0 || fben)) fail("a turned picture where none is wanted");
		pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0; colours <= 0;
	end
end
// the DDR: busy for one clock in four; the same on both boards' builds. Nothing may read it
reg [7:0] dn = 0; int unsigned vn = 0;
always @(posedge clk) begin
	dn <= dn + 8'd1; dbusy <= dn[1:0] == 0;
	vn <= (vn == 833332) ? 0 : vn + 1; vbl <= vn < 30000;
	if (dwe && !dbusy && go) ndd <= ndd + 1;
	if (drd) fail("a DDR read");
end

initial begin int k; reg [31:0] x;
	void'($value$plusargs("rot=%d", ROT)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD));
	void'($value$plusargs("size=%d", SIZE)); void'($value$plusargs("nowait=%d", NOWAIT));
	x = 32'h1234567; for (int i = 0; i < FULL; i++) begin x ^= x << 13; x ^= x >> 17; x ^= x << 5; img[i] = x[7:0]; end
	for (int i = 0; i < 32768; i++) begin shared[i] = 0; other[i] = 0; end
	program_();
	repeat (16000) @(posedge clk);                                            // the chips' start-up is over in both builds
	status(128'd1 | OPT);                                                     // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	load(8'd0, SIZE, 1);
	repeat (200) @(posedge clk);
	if (emu.memory_error) fail("a word came while one was waiting");
	if (!emu.rom_loaded) fail("the ROM's load");
	for (int i = 0; i < SIZE; i += 2) if (chip.mem[i >> 1] !== {img[i+1], img[i]}) fail("a word of the image in the SDRAM");
	if (NOWAIT != 0) begin $display("%s bigfight_emu, WAIT not looked at", wrong == 0 ? "PASS" : "FAIL"); $finish; end
	// what the loader did not bring: the vectors are read again after the reset below
	for (int i = SIZE; i < FULL; i += 2) chip.mem[i >> 1] = {img[i+1], img[i]};
	if (BAD != 0) chip.mem[BAD >> 1] = ~chip.mem[BAD >> 1];
	for (int i = 0; i < 256; i++) file[i] = 0;                                // the score table's entry: 58 bytes at 22A8, 00 ... 2E
	file[3] = 8'h40; file[5] = 8'hff; file[7] = 2; file[9] = 2; file[11] = 1; file[13] = 8'h11; file[14] = 4;
	{file[17], file[18], file[19]} = 24'h0022A8; file[20] = 8'h3A; file[22] = 8'h2E;
	load(8'd3, 24, 0);
	for (int i = 0; i < 58; i++) file[i] = 8'(i * 7 + 3);
	file[0] = 8'h00; file[57] = 8'h2E;
	load(8'd4, 58, 0);
	file[58] = file[0]; file[59] = file[1]; file[60] = file[2];
	file[0] = 8'hFF; file[1] = 8'h7E; file[2] = 8'h0C; file[3] = 0; load(8'd254, 4, 0);
	if ({emu.dsw1, emu.dsw2, emu.dsw3} != 24'hFF7E0C) fail("the switches");
	file[0] = file[58]; file[1] = file[59]; file[2] = file[60]; file[3] = 8'(3 * 7 + 3);
	// the reset again, so that the machine starts with the whole image
	status(OPT); while (!emu.game_running) @(posedge clk);
	status(128'd1 | OPT); while (emu.game_running) @(posedge clk);
	repeat (2000) @(posedge clk);
	status(OPT); while (!emu.game_running) @(posedge clk);
	go = 1;
	while (fr < FRAMES) @(posedge clk);
	if (BAD == 0) begin
		if ({shared['h7800], shared['h7801]} < 500 || {other['h7800], other['h7801]} < 500) fail("a CPU does not run");
		if ({shared['h7808], shared['h7809]} < 3 || {other['h7808], other['h7809]} < 3) fail("no frame interrupts");
		if ({shared['h7820], shared['h7821]} != 0 || {other['h7820], other['h7821]} != 0) fail("an interrupt that has no source");
		if (shared['h7812] != {file[4], file[5]}) fail("the saved scores in work RAM, read by the CPU");
		if (loud < 1000 || sounds < 5) fail("no sound");
		if (emu.memory_error || emu.game_fault) fail("the fault lamp"); if (lates != 0) fail("a line was late");
		save(8'd4, 58);
		for (int i = 0; i < 58; i++) if (got[i] !== file[i]) fail("a byte of the score file read back");
	end
	$display("END run %0d: %0d clocks run, %0d waits, loops %0d and %0d, %0d interrupts, %0d sounds, %0d reads, %0d refreshes, longest gap %0d ns, sound on %0d clocks, line late on %0d clocks",
		ROT, runclk, waits, {shared['h7800], shared['h7801]}, {other['h7800], other['h7801]}, {shared['h7808], shared['h7809]}, sounds, chip.reads, chip.refreshes, chip.worst_ref / 1000, loud, lates);
	if (wrong + chip.errors == 0) $display("PASS bigfight_emu run %0d", ROT); else $display("FAIL bigfight_emu run %0d: %0d wrong, %0d chip errors", ROT, wrong, chip.errors);
	$finish;
end
endmodule
