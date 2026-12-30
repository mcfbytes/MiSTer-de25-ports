// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/suna8_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, on the strict SDRAM chip and
// with made-up ROM data. Built twice, with MISTER_DE25 and without it: the two signatures of the running machine must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="",
	oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
module pll(input refclk, rst, output outclk_0, outclk_1, output locked);
de25_pll_core #(.LOCK(420)) p(.refclk(refclk), .rst(1'b0), .outclk_0(outclk_0), .outclk_1(outclk_1), .outclk_2(), .locked(locked));
endmodule
`endif
// 24, 48 and 24 MHz; the third at the phase of de25/core_mhz. The DE10 text locks 20 clocks later: its start-up is
// 18 clocks shorter (two refreshes, not eight) and it takes the lock without the two flops.
module de25_pll_core #(parameter integer LOCK = 400) (input refclk, rst, output reg outclk_0, outclk_1, outclk_2, output reg locked);
localparam integer Q = 10417;
integer n = 0;
initial begin outclk_0 = 0; outclk_1 = 0; locked = 0;
	forever begin #Q outclk_0 = 1; outclk_1 = 1; #Q outclk_1 = 0; #Q outclk_0 = 0; outclk_1 = 1; n = n + 1; locked = n >= LOCK; #Q outclk_1 = 0; end end
initial begin outclk_2 = 0; #(Q + `PHASE); forever begin outclk_2 = 1; #(2*Q) outclk_2 = 0; #(2*Q); end end
endmodule

module suna8_emu_tb;
import suna8_media_pkg::*;
int unsigned P = 1, FRAMES = 3, BAD = 0;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1, osd = 0; initial begin #400000 rst = 0; end

wire [12:0] A; wire [1:0] BA; wire ML, MH, CS, WE, RAS, CAS, CK, CKE; wire [15:0] DQ, dqo; wire dqoe;
wire vclk, hs, vs, de, cep, fben, dclk, dwe; wire [7:0] r, g, b, dbe; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi;
wire [31:0] fbb; reg dbusy = 0;
wire [383:0] bus;
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(1'b0), .PLL_REFRST(1'b0),
`endif
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(osd), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_BASE(fbb), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0), .DDRAM_WE(dwe),
	.SDRAM_CLK(CK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_nCS(CS), .SDRAM_nCAS(CAS),
	.SDRAM_nRAS(RAS), .SDRAM_nWE(WE));
wire ctl_oe = emu.media.u_controller.dq_oe;
assign DQ = (dqoe && !ctl_oe) ? dqo : 16'hzzzz;
`ifdef MISTER_DE25
suna8_sdram_model #(.DI(6500)) chip
`else
suna8_sdram_model #(.STRICT(0), .KEEP(1), .DI(3000)) chip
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
reg [7:0] img [0:(1<<22)-1], small_ [0:63];
task automatic load(input [7:0] ix, input int size); int n;
	fw[0] = 16'h55; fw[1] = {8'd0, ix}; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {8'd0, ix == 0 ? img[p+i] : small_[p+i]};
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

// ---- the made-up ROM: noise, and a program for each of the three CPUs. Brick Zone's is turned round with the core's own functions.
int pc;
function automatic [7:0] enc(input [7:0] want, input [19:0] a, input isop);
	enc = want;
	if (P == 5) for (int v = 0; v < 256; v++)
		if ((isop ? suna8_bus_pkg::suna8_brickzn_opcode_transform(v[7:0], a) : suna8_bus_pkg::suna8_brickzn_data_transform(v[7:0], a)) == want) enc = v[7:0];
endfunction
task automatic o(input [7:0] v); img[pc] = enc(v, pc[19:0], 1); pc++; endtask
task automatic d(input [7:0] v); img[pc] = enc(v, pc[19:0], 0); pc++; endtask
task automatic w(input [7:0] v, input [15:0] a); o(v); d(a[7:0]); d(a[15:8]); endtask   // an opcode with a 16-bit operand
task automatic jr(input [7:0] v, input int to); o(v); d(8'(to - pc - 1)); endtask
task automatic s1(input [7:0] v); img[pc] = v; pc++; endtask
task automatic program_; int l; reg [15:0] y;
	pc = 0;
	o(8'hF3); w(8'h31, 16'hE000);
	o(8'h3E); d(8'h11); w(8'h32, 16'hD100); o(8'h3E); d(8'h22); w(8'h32, 16'hD10F);      // the hiscore entry's first and last byte
	w(8'h21, 16'hC600); l = pc; o(8'h7D); o(8'hAC); o(8'h77); o(8'h23); o(8'h7C); o(8'hFE); d(8'hC8); jr(8'h20, l);   // palette
	w(8'h21, 16'hE000); l = pc; o(8'h7D); o(8'h84); o(8'h0F); o(8'h77); o(8'h23); o(8'h7C); o(8'hFE); d(8'hE8); jr(8'h20, l);   // sprites, 2 KB
	l = pc;
	w(8'h3A, 16'hC280); w(8'h32, 16'hD200); w(8'h3A, 16'hC2C0); w(8'h32, 16'hD201);      // the switches (Super Ranger's addresses)
	w(8'h3A, 16'h9234); w(8'h32, 16'hD202); w(8'h21, 16'hD300); o(8'h34); o(8'h2C); jr(8'h20, pc - 2);
	w(8'hC3, l[15:0]);
	pc = 'h66; o(8'hED); o(8'h45);
	y = (P == 5) ? 16'hC000 : 16'hA000;                  // the sound CPU writes noise to its chip, register by register
	pc = 'h80000; s1(8'hF3); s1(8'h21); s1(8'h00); s1(8'h10); l = pc;
	s1(8'h7E); s1(8'h32); s1(y[7:0]); s1(y[15:8]); s1(8'h23); s1(8'h7E); s1(8'h32); s1(y[7:0] + 8'd1); s1(y[15:8]); s1(8'h23);
	s1(8'h7C); s1(8'hE6); s1(8'h1F); s1(8'hF6); s1(8'h10); s1(8'h67); s1(8'h06); s1(8'h20); s1(8'h10); s1(8'hFE); s1(8'h18); s1(8'(l - pc - 1));
	pc = 'h90000; l = pc; s1(8'h3C); s1(8'hD3); s1(8'h00); s1(8'h18); s1(8'(l - pc - 1));
endtask

// sys/video_mixer.sv's DE10 text declares R_in inside a generate block: Quartus 17 finds it, Verilator does not and shows black
`ifdef MISTER_DE25
localparam LIT = 1;
`else
localparam LIT = 0;
`endif

// ---- the running machine, signed on every clk_sys from core_ready on
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0; reg vs_q = 0, de_q = 0, sees = 0;
wire [127:0] now = {emu.core.cpu_addr, emu.core.cpu_dout, emu.core.cpu_mreq_n, emu.core.cpu_wr_n, emu.core.cpu_rd_n, emu.core.sound_cpu_addr,
	emu.ce_pix, emu.hblank, emu.vblank, emu.hsync, emu.vsync, emu.video_r, emu.video_g, emu.video_b, emu.media.ctl_req, emu.media.ctl_ready,
	emu.media.ctl_addr, emu.hs_pause, emu.hs_write};
always @(posedge clk) if (emu.core_ready) begin
	sees <= 1; runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	if (al != 0) loud <= loud + 1;
	if (runclk % 200000 == 0) $display("SIG %0d %h %h", runclk, sig, asig);
end else if (sees && emu.status[0] == 0 && !rst && !emu.ioctl_download) fail("core_ready fell");
always @(posedge clk) if (emu.ioctl_wait) waits <= waits + 1;
always @(posedge vclk) if (cep && sees) begin
	vs_q <= vs; de_q <= de;
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) nonblack <= nonblack + 1; end
	if (de && !de_q) lines <= lines + 1;
	if (vs && !vs_q) begin
		fr <= fr + 1;
		$display("PIC frame %0d: %0d lines, %0d pixels, %0d not black, %0d DDR writes", fr, lines, pix, nonblack, ndd);
		if (fr > 1 && (lines != 224 || pix != 224 * 256 || (LIT && nonblack < 1000))) fail("the picture");
		if (fr > 2 && P == 5 && ndd != 224 * 256) fail("the turned picture's writes");
		if (P != 5 && (ndd != 0 || fben)) fail("a turned picture where none is wanted");
		pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0;
	end
end
`ifdef MISTER_DE25
always @(posedge dclk) begin dbusy <= ($urandom & 3) == 0; if (dwe && !dbusy && sees) ndd <= ndd + 1; end
`else
always @(posedge dclk) if (dwe && sees) ndd <= ndd + 1;
`endif

initial begin int size, k; reg [31:0] x;
	void'($value$plusargs("P=%d", P)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD));
	size = int'(media_image_size_for_profile(P[2:0]));
	x = 32'h1234567; for (int i = 0; i < size; i++) begin x ^= x << 13; x ^= x >> 17; x ^= x << 5; img[i] = x[7:0]; end
	program_();
	while (!emu.media_initialized) @(posedge clk);
	repeat (2000) @(posedge clk);
	status(128'd1);                                          // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	load(8'd0, size);
	if (emu.image_size != size) fail("the image's size");
	if (BAD != 0) chip.mem[BAD] = ~chip.mem[BAD];
	small_[0] = P[7:0]; load(8'd1, 1);
	small_[0] = 8'h5a; small_[1] = 8'hc3; load(8'd254, 2);
	{small_[0], small_[1], small_[2], small_[3], small_[4], small_[5], small_[6], small_[7]} = {32'h100, 16'h100, 16'h2};
	{small_[8], small_[9], small_[10], small_[11], small_[12], small_[13], small_[14], small_[15]} = {16'h2, 16'h1, 16'h4, 8'h4, 8'h0};
	{small_[16], small_[17], small_[18], small_[19], small_[20], small_[21], small_[22], small_[23]} = {32'h0000D100, 16'h0010, 8'h11, 8'h22};
	load(8'd3, 24);
	for (int i = 0; i < 16; i++) small_[i] = 8'hA0 + 8'(i); small_[0] = 8'h11; small_[15] = 8'h22;
	load(8'd4, 16);
	for (int i = 0; i < size / 2; i++) if (i != BAD && chip.mem[i] !== {img[2*i+1], img[2*i]}) fail("a word of the image in the SDRAM");
	k = 0; while (!emu.media_ready && !emu.media_verify_failed && k < 20000000) begin @(posedge clk); k++; end
	if (BAD != 0) begin
		if (emu.media_verify_failed && !emu.core_ready) $display("PASS a wrong word stops the start"); else $display("FAIL a wrong word was not seen");
		$finish; forever @(posedge clk);
	end
	if (!emu.media_ready || emu.media_bytes_dropped) fail("the image check");
	if ({emu.dip_switch_1, emu.dip_switch_2} != 16'h5ac3) fail("the DIP switches");
	if (!emu.hs_configured) fail("the hiscore entry");
	status(128'd0);
	k = 0; while (!emu.core_ready && k < 1000000) begin @(posedge clk); k++; end
	if (!emu.core_ready) begin fail("core_ready never rose"); $finish; end
	while (fr < FRAMES) @(posedge clk);
	for (int i = 0; i < 16; i++) if (emu.core.u_main_memory.work_ram['h900 + i] !== small_[i]) fail("the saved scores in work RAM");
	if (P == 1 && {emu.core.u_main_memory.work_ram['ha00], emu.core.u_main_memory.work_ram['ha01]} !== 16'h5ac3) fail("the DIP switches, read by the CPU");
	if (emu.core.u_main_memory.work_ram['ha02] !== img['h11234]) fail("a byte of banked ROM, read by the CPU");
	if (loud < 1000) fail("no sound");
	$display("END profile %0d: %0d clocks run, %0d waits, %0d reads, %0d refreshes, longest gap %0d ns, sound on %0d clocks, sig %h %h",
		P, runclk, waits, chip.reads, chip.refreshes, chip.worst_ref / 1000, loud, sig, asig);
	if (wrong + chip.errors == 0) $display("PASS suna8_emu profile %0d", P); else $display("FAIL suna8_emu profile %0d: %0d wrong, %0d chip errors", P, wrong, chip.errors);
	$finish;
end
endmodule
