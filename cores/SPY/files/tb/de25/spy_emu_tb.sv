// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/spy_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, the strict SDRAM chip and a made-up
// image (spy_prog.py). Built with MISTER_DE25 and without it: the signatures must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module spy_pll(input wire refclk, reset, output wire clk, clk_sdram, locked);
de25_pll_core p(.refclk(refclk), .rst(1'b0), .outclk_0(clk), .outclk_1(clk_sdram), .locked(locked));
endmodule
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
`endif
// 48 MHz twice, the second at the phase of de25/core_mhz (DE10: 5.208 ns). LOCK: the clock at which the PLL locks; the DE10 text
// lacks the two flops on the lock, so its PLL locks later here, and both machines start on the same clock
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, output reg locked);
localparam integer H = 10416;
integer n = 0;
initial begin outclk_0 = 0; locked = 0; forever begin #H outclk_0 = 1; n = n + 1; locked = n >= `LOCK; #H outclk_0 = 0; end end
initial begin outclk_1 = 0; #(H + `PHASE); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
endmodule

module spy_emu_tb;
localparam integer FULL = 'h230100;
int SIZE = `IMAGE;                         // what the loader takes; the rest is put into the chip and the sound ROM by hand
int unsigned ROT = 0, FRAMES = 8, BAD = 0;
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
wire ctl_oe = emu.u_roms.sdram_write_enable;
integer c_err, c_rd, c_wr, c_act, c_ref, c_long; wire [15:0] dqc;
// the chip's data come back 3 ns after they leave it
assign dqc = ctl_oe ? DQ : 16'hzzzz;
reg [15:0] dqr = 0; always @(dqc) dqr <= #3000 dqc;
assign DQ = ctl_oe ? 16'hzzzz : dqr;
spy_sdram_strict chip(.clk(CK), .cke(CKE), .ncs(CS), .nras(RAS), .ncas(CAS), .nwe(WE), .ba(BA), .a(A), .dqm({MH, ML}), .dq(dqc), .fpga_oe(ctl_oe),
	.errors(c_err), .reads(c_rd), .writes(c_wr), .acts(c_act), .refreshes(c_ref), .long_acts(c_long));
function automatic [23:0] place(input [1:0] b, input [21:0] w); place = {b, w[20:9], w[21], w[8:0]}; endfunction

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
wire [127:0] OPT = 128'(ROT) << 48;                             // Rotation: 0 as it is, 1 and 2 turned, 3 = 180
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
reg [7:0] img [0:FULL-1], file [0:FULL-1], save_ [0:83];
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
`define G emu.u_game
`define M emu.u_game.u_main
`define V emu.u_game.u_video
`define S emu.u_sound
wire [255:0] now = {`G.debug_addr, `G.cpu_dout, `G.rnw, `G.transfer, emu.main_data, `G.irq_n, `M.pmc_ram_addr, `M.pmc_ram_write, `M.pmc_write, `M.pmc_start, `M.pmc_irq_n,
	`S.cpu_addr, `S.cpu_dout, `S.mreq_n, `S.iorq_n, `S.rd_n, `S.wr_n, `S.wait_n, `S.debug_irq_n, `S.debug_nmi_n, emu.pcm_cs, emu.pcm_ok, emu.pcm0_addr, emu.pcm1_addr,
	emu.f_addr, emu.a_addr, emu.b_addr, emu.f_ok, emu.a_ok, emu.b_ok, emu.o_ok, emu.paused, emu.state_addr[9:0], emu.game_watchdog};
wire [63:0] now2 = {emu.red, emu.green, emu.blue, emu.ce_pix, emu.hs, emu.vs, emu.lhbl, emu.lvbl, `V.op, `V.shadow, `V.o_addr, 4'd0};
wire [63:0] masked = {dbe[7] ? ddi[63:32] : 32'd0, dbe[0] ? ddi[31:0] : 32'd0};
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2} ^ {now[255:192] << 3}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ now2 ^ {4'd0, r, g, b, hs, vs, de, cep, 32'd0}) * 64'h100000001b3 + (vsig >> 47);     // the game's picture and the core's outputs
	if (al != 0) loud <= loud + 1;
	if (|emu.pcm_ok) pcm <= pcm + 1;
	if (`M.pmc_write) pmc <= pmc + 1;
	if (`V.shadow && emu.ce_pix) shaded <= shaded + 1;
	if (runclk % 100000 == 99999) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
	if (fr > 0 && runclk % 800000 == 0) $display("FB %0d %b %h %0d %0d %0d %0d %b", runclk, fben, fbase, fw, fh, fst, ffm, fbl);
	// the framebuffer's words in their order, not their clocks, from the first whole frame (a change of buffer): the two builds
	// begin the half frame before it, black, a word or two apart
	if (dwe && !dbusy) begin buf_q <= dad[28:21]; if (buf_q != 0 && buf_q != dad[28:21]) whole <= 1; end
	if (dwe && !dbusy && (whole || buf_q != 0 && buf_q != dad[28:21])) begin
		wsig <= (wsig ^ {dad, dbe, 27'd0} ^ masked) * 64'h100000001b3 + (wsig >> 47); wn <= wn + 1;
		if (wn % 5000 == 4999) $display("WR %0d %h", wn, wsig);
	end
	if (led) fail("the user LED: the ROM or the picture's queue");
	if (emu.game_watchdog) fail("the watchdog");
end
always @(posedge clk) if (emu.game_reset || !go) begin vn <= 0; vbl <= 0; end else begin vn <= (vn == 799999) ? 0 : vn + 1; vbl <= vn < 30000; end      // the HDMI side: 60 Hz
always @(posedge clk) if (bus[37]) waits <= waits + 1;
always @(posedge vclk) if (cep && go) begin
	vs_q <= vs; de_q <= de; rgb_q <= {r, g, b};
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) nonblack <= nonblack + 1; if ({r, g, b} != rgb_q) colours <= colours + 1; end
	if (de && !de_q) lines <= lines + 1;
	if (vs && !vs_q) begin
		fr <= fr + 1;
		$display("PIC frame %0d: %0d lines, %0d pixels, %0d not black, %0d changes, %0d shaded, %0d DDR writes", fr, lines, pix, nonblack, colours, shaded, ndd);
		if (fr > 1 && (lines != 224 || pix != 224 * 304)) fail("the picture's size");
		if (fr > 3 && (nonblack < 20000 || colours < 10000)) fail("the picture is empty");
		if (fr > 6 && BAD == 0 && shaded == 0) fail("no sprite's shadow in the picture");
		if (fr > 5 && ndd != (ROT == 0 ? 0 : 224 * 304)) fail("the framebuffer's writes");
		if (fr > 8 && (fben != (ROT != 0) || fbl)) fail("the framebuffer's enable");
		pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0; colours <= 0; shaded <= 0;
	end
end
// the DDR takes a write in 72 ns and more, the same in both builds
reg [7:0] dn = 0;
always @(posedge clk) begin dn <= dn + 8'd1; dbusy <= dn[1:0] == 0; if (dwe && !dbusy && go) ndd <= ndd + 1; end
function automatic [7:0] ram(input [12:0] at);
`ifdef MISTER_DE25
	ram = `M.u_work.u_ram.u_mem.g_one.u_tdp.mem[at];
`else
	ram = `M.u_work.u_ram.mem[at];
`endif
endfunction
function automatic [12:0] score(input int i); score = i < 80 ? 13'h9A0 + 13'(i) : 13'h836 + 13'(i - 80); endfunction

initial begin int k, n; string f;
	void'($value$plusargs("rot=%d", ROT)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD));
	void'($value$plusargs("rom=%s", f)); n = $fopen(f, "rb"); if ($fread(img, n) != FULL) begin $display("FAIL no image"); $finish; end
	while (emu.global_reset !== 1'b0 || $time < 1000000) @(posedge clk);
	while (emu.u_roms.init) @(posedge clk);
	$display("TIME initialized at %0d", $time);
	repeat (9000) @(posedge clk);
	status(128'd1 | OPT);                                                     // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	// the MRA's order: the image (0), the scores' places (3; the real file waits 8.8 s, this one 2000 clocks), the saved scores (4)
	for (int i = 0; i < SIZE; i++) file[i] = img[i];
	load(8'd0, SIZE);
	k = 0; while (!emu.image_ready && k < 1000000) begin @(posedge clk); k++; end
	if (!emu.image_ready || led) begin fail("the ROM's load"); $finish; end
	for (int i = 0; i < SIZE && i < 'h28000; i++) if (emu.u_roms.main_rom[i] !== img[i]) fail("a byte of the main ROM");
	for (int i = 'h1A8000; i < SIZE && i < 'h1B0000; i++) if (emu.u_roms.sound_rom[i - 'h1A8000] !== img[i]) fail("a byte of the sound ROM");
	for (int i = 'h28000; i < FULL; i += 2) begin automatic reg [1:0] bk = i < 'hA8000 ? 2'd0 : i < 'h1A8000 ? 2'd3 : 2'd2; automatic reg [15:0] w = {img[i+1], img[i]};
		if (i < SIZE && (chip.mem[place(bk, 22'(i >> 1))] !== w || bk == 0 && chip.mem[place(2'd1, 22'(i >> 1))] !== w)) fail("a word of the image in the SDRAM");
		chip.mem[place(bk, 22'(i >> 1))] = w; chip.mv[place(bk, 22'(i >> 1))] = 1;
		if (bk == 0) begin chip.mem[place(2'd1, 22'(i >> 1))] = w; chip.mv[place(2'd1, 22'(i >> 1))] = 1; end
	end
	for (int i = 0; i < 'h8000; i++) emu.u_roms.sound_rom[i] = img['h1A8000 + i];
	if (BAD != 0) emu.u_roms.main_rom[BAD] = ~emu.u_roms.main_rom[BAD];
	{file[0], file[1], file[2], file[3], file[4], file[5], file[6], file[7]} = 64'h000007D0_00FF0004;
	{file[8], file[9], file[10], file[11], file[12], file[13], file[14], file[15]} = 64'h00040001_00080400;
	{file[16], file[17], file[18], file[19], file[20], file[21], file[22], file[23]} = 64'h000009A0_50110000;
	{file[24], file[25], file[26], file[27], file[28], file[29], file[30], file[31]} = 64'h00000836_04000000;
	load(8'd3, 32);
	for (int i = 0; i < 84; i++) begin save_[i] = 8'(i * 7 + 3); file[i] = save_[i]; end
	load(8'd4, 84);
	go = 1;
	status(OPT);
	while (fr < 3) @(posedge clk);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);                     // a pad: buttons and directions
	for (int i = 0; i < 3; i++) begin io_d <= (i == 0) ? 16'h02 : (i == 1) ? 16'h0035 : 16'h0; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0;
	while (fr < FRAMES) @(posedge clk);
	n = {ram(13'h1810), ram(13'h1811)};
	if (BAD == 0) begin
		if (emu.joystick_0 != 32'h35 || emu.p1_in != 8'h8B) fail("the pad");
		if (n < FRAMES - 6) fail("the main CPU's interrupts");
		if (`S.u_bus.ram['h10] == 0) fail("the sound CPU's interrupts");
		if (`S.u_bus.ram['h12] == 0) fail("the sound CPU's timer");
		if (loud < 1000 || pcm < 100) fail("no sound");
		if (pmc < 100) fail("the 052591 writes nothing");
		for (int i = 0; i < 84; i++) if (ram(score(i)) !== save_[i]) fail("the saved scores in the work RAM");
`ifdef MISTER_DE25
		`M.u_work.u_ram.u_mem.g_one.u_tdp.mem[13'h9A5] = 8'h5E;                      // the game changes a byte
`else
		`M.u_work.u_ram.mem[13'h9A5] = 8'h5E;
`endif
		osd = 1;                                                             // the menu opens: the core offers its scores
		k = 0; while (!emu.hs_upload_req && k < 20000000) begin @(posedge clk); k++; end
		if (!emu.hs_upload_req) fail("no save asked for"); else begin
			go = 0; save(8'd4, 84);
			for (int i = 0; i < 84; i++) if (got[i] !== (i == 5 ? 8'h5E : save_[i])) fail("a byte of the scores read back");
		end
	end
	$display("END run %0d: %0d clocks run, %0d waits, interrupts %0d main, %0d and %0d sound, %0d samples fetched, %0d writes of the 052591, sound on %0d clocks", ROT, runclk, waits,
		n, `S.u_bus.ram['h10], `S.u_bus.ram['h12], pcm, pmc, loud);
	$display("CHIP %0d errors, %0d reads, %0d writes, %0d refreshes", c_err, c_rd, c_wr, c_ref);
`ifdef MISTER_DE25
	wrong += c_err;                                                          // the DE10's board has another chip
`endif
	if (wrong == 0) $display("PASS spy_emu run %0d", ROT); else $display("FAIL spy_emu run %0d: %0d wrong", ROT, wrong);
	$finish;
end
endmodule
