// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/snk_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, the SDRAM chip and a made-up ROM with a program for
// each CPU. Built with MISTER_DE25 and, as the DE10 text (snk_ref.py), without: the signatures must agree on every clock.
`timescale 1ps/1ps
`include "snk_game.svh"
`ifndef MISTER_DE25
module pll(input refclk, rst, output outclk_0, outclk_1, outclk_2, locked);
de25_pll_core p(.refclk(refclk), .rst(1'b0), .outclk_0, .outclk_1, .outclk_2, .locked);
endmodule
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout, oe_out);
assign dataout = outclock ? datain_h : datain_l;
endmodule
`endif
// 72 MHz three times, at the phases of de25/core_mhz. The DE10 text locks 40 clocks later: it lacks the two flops on
// the lock, and its SDRAM start-up is 38 clocks shorter (two refreshes, not eight).
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, outclk_2, output reg locked);
localparam integer H = 6944;
integer n = 0;
initial begin outclk_0 = 0; locked = 0; forever begin #H outclk_0 = 1; n = n + 1; #1 locked = n >= `LOCK; #(H - 1) outclk_0 = 0; end end
initial begin outclk_1 = 0; #(H + `PHASE); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
initial begin outclk_2 = 0; #(H + `CAPT); forever begin outclk_2 = 1; #H outclk_2 = 0; #H; end end
endmodule

module snk_emu_tb;
localparam integer FULL = `GAME_FULL;
int SIZE = `GAME_SHORT;                    // what is sent; the rest of the chip is filled by hand
int unsigned RUN = 0, FRAMES = 8, BAD = 0, ALL = 0;
int PER = 10;      // clocks a byte that a load may take
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1, osd = 0; initial begin #400000 rst = 0; end
wire [12:0] A; wire [1:0] BA; wire ML, MH, CS, WE, RAS, CAS, CK, CKE; wire [15:0] DQ, dqo; wire dqoe;
wire vclk, hs, vs, de, cep, fben, dwe; wire [7:0] r, g, b; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi; reg dbusy = 0;
wire [383:0] bus;
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(1'b0), .PLL_REFRST(1'b0),
`endif
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(osd), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_BUSY(dbusy), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0), .DDRAM_WE(dwe),
	.SDRAM_CLK(CK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_nCS(CS), .SDRAM_nCAS(CAS),
	.SDRAM_nRAS(RAS), .SDRAM_nWE(WE));
wire ctl_oe = `CTL_OE;
assign DQ = (dqoe && !ctl_oe) ? dqo : 16'hzzzz;
`ifdef MISTER_DE25
snk_sdram_model #(.DC(2000), .DI(500)) chip
`else
snk_sdram_model #(.STRICT(0), .KEEP(1), .DC(2000), .DI(500)) chip
`endif
	(.clk_pin(CK), .cke(CKE), .cs_n(CS), .ras_n(RAS), .cas_n(CAS), .we_n(WE), .ba(BA), .a(A), .dqm({MH, ML}), .dq_i(DQ), .dq_i_oe(ctl_oe), .dq_o(dqo), .dq_o_oe(dqoe));

// ---- the link: the download player's frames, and the status words and pads straight on the bus
wire clk = emu.clk_sys;
int unsigned n = 0; always @(posedge clk) n <= n + 1;
reg w_v = 0, w_head = 0; reg [31:0] w_d = 0; wire a_go, own, hold, strobe; wire [3:0] sel; wire [15:0] din;
reg io_en = 0, io_st = 0; reg [15:0] io_d = 0;
hps_ocram_fplay #(.GAP(`GAP)) player(.clk_sys(clk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37]), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));
assign bus[31:16] = own ? din : io_d;
assign bus[33] = own ? strobe : io_st;
assign bus[34] = own ? sel[0] : io_en;
assign bus[35] = own ? sel[1] : 1'b0;
assign bus[45:38] = 0;
assign bus[94:46] = 0;
int unsigned wrong = 0;
// run 1: turned, doubled with scanlines, pause while the OSD is open. run 2: black lines, dimmed pause
wire [127:0] OPT = `GAME_OPTX ^ ((RUN == 0) ? 128'd0 : (RUN == 1) ? (128'd1 << 3) | (128'd2 << 4) | (128'd1 << 20) : (128'd5 << 4) | (128'd3 << 20));
task automatic fail(input string s); wrong++; if (wrong < 12) $display("FAIL %s at %0t", s, $time); endtask
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 1000000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] fw [0:257];
task automatic frame(input int len);
	entry(1, {8'd0, len[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((len + 1) >> 1));
	for (int j = 0; j < len; j += 2) entry(0, {(j + 1 < len) ? fw[j+1] : 16'd0, fw[j]});
endtask
reg [7:0] img [0:FULL-1], file [0:255];
task automatic load(input [7:0] ix, input int size); int c;     // index 0 from img, any other from file
	fw[0] = 16'h55; fw[1] = {8'd0, ix}; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += c) begin
		c = (size - p > 256) ? 256 : size - p;
		fw[0] = 16'h54; for (int i = 0; i < c; i++) fw[i+1] = {8'd0, ix == 0 ? img[p+i] : file[p+i]};
		frame(c + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
task automatic words(input [15:0] cmd, input [127:0] v, input int count);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i <= count; i++) begin io_d <= (i == 0) ? cmd : v[(i-1)*16 +: 16]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask

// ---- the made-up ROM: noise, and a program for each CPU
int pc;
task automatic w(input [15:0] v); img[pc] = v[15:8]; img[pc+1] = v[7:0]; pc += 2; endtask
task automatic l(input [31:0] v); w(v[31:16]); w(v[15:0]); endtask
task automatic a(input [15:0] op, input [31:0] v); w(op); l(v); endtask                                             // op and a long
task automatic mw(input [15:0] v, input [31:0] to); w(16'h33FC); w(v); l(to); endtask                                // move.w #v,to
task automatic mb(input [7:0] v, input [31:0] to); w(16'h13FC); w({8'd0, v}); l(to); endtask                         // move.b #v,to
task automatic br(input [15:0] op, input int to); w(op); w(16'(to - pc)); endtask                                    // bra.w, dbra
task automatic z(input [63:0] v, input int count); for (int i = count - 1; i >= 0; i--) begin img[pc] = v[8*i +: 8]; pc++; end endtask
`include "snk_game_prog.svh"

`ifdef MISTER_DE25
localparam QUEUE = 1;                      // without this board's queue the DE10 text's turned picture loses what the bench's DDR port does not take
`else
localparam QUEUE = 0;
`endif

// ---- the running machine, signed on every clk_sys from the moment the CPUs may go
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0, colours = 0, darkl = 0, held = 0, zram = 0; reg vs_q = 0, de_q = 0, go = 0, lit = 0;
reg [23:0] rgb_q = 0;
reg [15:0] shared [0:127];
wire [319:0] now = `GAME_NOW;
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2} ^ {now[255:192] << 3} ^ {now[319:256] << 4}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);     // the core's outputs, after all its video modules
	if (al != 0) loud <= loud + 1;
	if (emu.pause_cpu) held <= held + 1;
	if (`GAME_WR && `GAME_A[23:8] == `GAME_SHARED) begin
		if (!emu.m68k_uds_n) shared[`GAME_A[7:1]][15:8] <= emu.m68k_dout[15:8];
		if (!emu.m68k_lds_n) shared[`GAME_A[7:1]][7:0]  <= emu.m68k_dout[7:0];
	end
	if (runclk % 200000 == 0) $display("SIG %0d %h %h %h", runclk, sig, asig, RUN == 2 ? 64'd0 : vsig);
	// the pads and the OSD
	if (RUN != 0) osd <= (runclk % 300007) > 240000;      // a new phase against the made clocks each time
end
always @(posedge vclk) if (cep && go) begin
	vs_q <= vs; de_q <= de; rgb_q <= {r, g, b};
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) begin nonblack <= nonblack + 1; lit <= 1; end if ({r, g, b} != rgb_q) colours <= colours + 1; end
	if (de && !de_q) lines <= lines + 1;
	if (!de && de_q) begin if (!lit) darkl <= darkl + 1; lit <= 0; end
	if (vs && !vs_q) begin
		fr <= fr + 1;
		$display("PIC frame %0d: %0d lines, %0d dark, %0d pixels, %0d not black, %0d changes, %0d DDR writes", fr, lines, darkl, pix, nonblack, colours, ndd);
		if (fr > 1 && (lines != `GAME_LINES * (RUN == 0 ? 1 : 2) || pix != 256 * lines)) fail("the picture's size");
		if (fr > 5 && (nonblack < 10000 || colours < 5000)) fail("the picture is empty");
		if (fr > 3 && QUEUE && RUN == 1 && ndd != 256 * `GAME_LINES * 2) fail("the turned picture's writes");
		if (fr > 5 && QUEUE && RUN == 2 && (darkl < `GAME_LINES || darkl > `GAME_LINES + 12)) fail("the black lines");
		if (RUN != 1 && (ndd != 0 || fben)) fail("a turned picture where none is wanted");
		pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0; colours <= 0; darkl <= 0;
	end
end
reg [7:0] dn = 0;
always @(posedge clk) begin dn <= dn + 8'd1; dbusy <= dn[1:0] == 0; if (dwe && !dbusy && go) ndd <= ndd + 1; end

initial begin reg [31:0] x;
	void'($value$plusargs("run=%d", RUN)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD));
	if ($test$plusargs("all")) begin SIZE = FULL; PER = 20; end      // 20 clocks a byte: a host that is told to wait
	x = 32'h1234567; for (int i = 0; i < FULL; i++) begin x ^= x << 13; x ^= x >> 17; x ^= x << 5; img[i] = x[7:0]; end
	for (int i = 0; i < 128; i++) shared[i] = 0;
	program_();
	while (n < 20000) @(posedge clk);
	words(16'h1e, 128'd1 | OPT, 8);                                          // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	{file[1], file[0]} = `GAME_PCB; load(8'd1, `GAME_PCB_N);
	load(8'd0, SIZE);
	for (int i = 0; i < SIZE; i++) if (((i & 1) != 0 ? chip.mem[i >> 1][7:0] : chip.mem[i >> 1][15:8]) !== img[i]) fail("a byte of the image in the SDRAM");
	for (int i = SIZE; i < FULL; i += 2) chip.mem[i >> 1] = {img[i], img[i+1]};
	if (SIZE != FULL) game_poke();                                          // and the ROMs that lie in the FPGA
	else game_rom_check();
	if (BAD != 0) chip.mem[BAD] = ~chip.mem[BAD];
	file[0] = 8'hbf; file[1] = 8'h7f; load(8'd254, 2);
	if (emu.sw[0] !== 8'hbf || emu.sw[1] !== 8'h7f) fail("the DIP switches");
	game_loads();
	// from here on both builds go by the clock: the link takes a few clocks more in one of them
	$display("LOAD %0d clocks", n);
	if (n >= SIZE * PER + 60000) fail("the load took too long");
	while (n < SIZE * PER + 60000) @(posedge clk);
	words(16'h02, 128'h0211, 1);                                              // pad 1: right, fire, a coin
	words(16'h1a, 128'h007f_0000, 2);                                         // and its left stick to the right
	words(16'h1e, OPT, 8);
	go = 1;
	while (fr < FRAMES) @(posedge clk);
	if (BAD == 0) begin
		if ({shared['h0], shared['h1]} < 300) fail("the CPU does not run");
		if ({shared['h8], shared['h9]} < FRAMES - 5) fail("no frame interrupts");
		if ({shared['h20], shared['h21]} != 0) fail("an interrupt that has no source");
		if (shared['h12] == 0) fail("nothing from the sound CPU");
		if (loud < 1000) fail("no sound");
		if (RUN != 0 && held < 100000) fail("no pause");
		game_checks();
	end
	$display("END run %0d: %0d clocks run, %0d loops, %0d interrupts, sound CPU at %0d, paused %0d, %0d reads, %0d refreshes, longest gap %0d ns, sound on %0d clocks, sig %h %h",
		RUN, runclk, {shared['h0], shared['h1]}, {shared['h8], shared['h9]}, shared['h12], held, chip.reads, chip.refreshes, chip.worst_ref / 1000, loud, sig, asig);
	if (wrong + chip.errors == 0) $display("PASS snk_emu run %0d", RUN); else $display("FAIL snk_emu run %0d: %0d wrong, %0d chip errors", RUN, wrong, chip.errors);
	$finish;
end
endmodule
