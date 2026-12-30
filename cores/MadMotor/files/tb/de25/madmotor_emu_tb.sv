// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/madmotor_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, the strict SDRAM chip and small programs
// of our own for both games. Built with MISTER_DE25 and without it: the signatures must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module madmotor_pll(input wire refclk, reset, output wire outclk, locked);
wire sh; de25_pll_core p(.refclk(refclk), .rst(1'b0), .outclk_0(outclk), .outclk_1(sh), .locked(locked));
endmodule
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "", oe_reg = "", power_up_high = "", width = 1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
`endif
// 60 MHz twice, the second at the phase of de25/core_mhz (the DE10 turns its clock over in an output cell: the same). LOCK: the clock at which the PLL locks; the DE10
// text lacks the two flops on the lock, so its PLL locks later here, and both machines start on the same clock
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, output reg locked);
localparam integer H = 8333;
integer n = 0;
initial begin outclk_0 = 0; locked = 0; forever begin #H outclk_0 = 1; n = n + 1; locked = n >= `LOCK; #H outclk_0 = 0; end end
initial begin outclk_1 = 0; #(H + `PHASE); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
endmodule

module madmotor_emu_tb;
localparam integer SIZE = 'h2b0000;       // +full loads it, over the link and from the DDR; else the parts that count are put in place by hand
localparam integer SIZE_S = 'h260000;       // the sound program, then the two sample ROMs
int unsigned ROT = 0, FRAMES = 8, BAD = 0, CRT = 0; bit bandit = 0;
reg clk_a = 0; always #20345 clk_a = ~clk_a;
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
	.CLK_AUDIO(clk_a), .OSD_STATUS(osd), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_BASE(fbase), .FB_WIDTH(fw), .FB_HEIGHT(fh), .FB_STRIDE(fst), .FB_FORCE_BLANK(fbl), .FB_FORMAT(ffm), .FB_VBL(vbl), .FB_LL(1'b0), .LED_USER(led), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(ddo), .DDRAM_DOUT_READY(dready), .DDRAM_WE(dwe), .DDRAM_RD(drd),
	.SDRAM_CLK(CK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_DQML(ML), .SDRAM_DQMH(MH), .SDRAM_nCS(CS), .SDRAM_nCAS(CAS),
	.SDRAM_nRAS(RAS), .SDRAM_nWE(WE));
`define G emu.board.game.game
`define C emu.board.memory.controller
wire ctl_oe = `C.dq_oe;                          // the DE10 build has this net from madmotor_emu.sh's copy
integer c_err, c_rd, c_wr, c_act, c_ref, c_long; wire [15:0] dqc;
// the chip's data come back 3 ns after they leave it
assign dqc = ctl_oe ? DQ : 16'hzzzz;
reg [15:0] dqr = 0; always @(dqc) dqr <= #3000 dqc;
assign DQ = ctl_oe ? 16'hzzzz : dqr;
madmotor_sdram_strict #(.ROWS_ALL(1)) chip(.clk(CK), .cke(CKE), .ncs(CS), .nras(RAS), .ncas(CAS), .nwe(WE), .ba(BA), .a(A), .dqm({MH, ML}), .dq(dqc), .fpga_oe(ctl_oe),
	.errors(c_err), .reads(c_rd), .writes(c_wr), .acts(c_act), .refreshes(c_ref), .long_acts(c_long));
function automatic [23:0] place(input [1:0] b, input [21:0] w); place = {b, w[20:9] ^ {3'd0, w[21], 8'd0}, w[21], w[8:0]}; endfunction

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
wire [127:0] OPT = (128'(ROT) << 44) | (128'(CRT) << 54);           // Rotation 0 as it is, 1 and 2 turned, 3 = 180; CRT Adjust on, H-Size and H-Position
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
reg [7:0] img [0:SIZE-1], file [0:SIZE-1];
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

task automatic from_ddr();                                                                // the host writes the image to the DDR and says its length: no data
	dat[0] = 16'h55; dat[1] = 16'h0000; frame(2);
	dat[0] = 16'h53; dat[1] = 16'h0001; dat[2] = 16'(SIZE & 'hffff); dat[3] = 16'(SIZE >> 16); frame(4);
	repeat (200) @(posedge clk);
	dat[0] = 16'h53; dat[1] = 16'h0000; frame(2);
endtask

// ---- the running machine, signed on every clk_sys from the moment the ROM is in
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, wsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0, colours = 0, shaded = 0, wn = 0, vn = 0, pcm = 0, pmc = 0; reg vs_q = 0, de_q = 0, go = 0;
reg [23:0] rgb_q = 0; reg [7:0] buf_q = 0; reg whole = 0;
wire [319:0] now = {`G.address, `G.write_data, `G.read_data, `G.be, `G.request, `G.write_strobe, `G.ready, `G.phi1, `G.phi2, `G.main_ok, `G.main_data, `G.tile_ok, `G.tile_addr[0], `G.tile_addr[1], `G.tile_addr[2],
	`G.sprite_ok, `G.sprite_addr, `G.sound_latch, `G.sound_irq, `G.debug_sound_address, `G.debug_sound_data, `G.debug_sound_write, `G.audio.oki1_data, `G.audio.oki2_data, `G.audio.ram_data,
	`G.mcu.port0_latch, `G.mcu.port2_latch, `G.mcu_irq5, `G.track_data, emu.board.mem_req, emu.board.mem_ok, 8'd0};
// colours count while their enable is on: between two enables the palette's port may show a word that the CPU writes there (NOTES, "RAMs")
wire [63:0] now2 = {emu.pixel_valid ? emu.board_rgb24 : 24'd0, emu.pixel_valid, emu.board_hs, emu.board_vs, emu.board_hblank, emu.board_vblank, `G.plane_pixel[0], `G.plane_pixel[1], `G.plane_pixel[2], `G.plane_pixel[3], 3'd0};
wire [63:0] masked = {dbe[7] ? ddi[63:32] : 32'd0, dbe[0] ? ddi[31:0] : 32'd0};
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2} ^ {now[255:192] << 3} ^ {now[319:256] << 4}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ now2 ^ {4'd0, cep ? {r, g, b} : 24'd0, hs, vs, de, cep, 32'd0}) * 64'h100000001b3 + (vsig >> 47);     // the game's picture and the core's outputs
	if (al != 0) loud <= loud + 1;
	if (`G.debug_sound_write) pcm <= pcm + 1;
	if (`G.sound_irq) pmc <= pmc + 1;
	if (`G.plane_pixel[3][3:0] != 0 && emu.pixel_valid) shaded <= shaded + 1;
	if (runclk % 100000 == 99999) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
	if (fr > 0 && runclk % 800000 == 0) $display("FB %0d %b %h %0d %0d %0d %0d %b", runclk, fben, fbase, fw, fh, fst, ffm, fbl);
	// the framebuffer's words in their order, not their clocks, from the first whole frame (a change of buffer): the two builds
	// begin the half frame before it, black, a word or two apart
	if (dwe && !dbusy) begin buf_q <= dad[28:21]; if (buf_q != 0 && buf_q != dad[28:21]) whole <= 1; end
	if (dwe && !dbusy && (whole || buf_q != 0 && buf_q != dad[28:21])) begin
		wsig <= (wsig ^ {dad, dbe, 27'd0} ^ masked) * 64'h100000001b3 + (wsig >> 47); wn <= wn + 1;
		if (wn % 5000 == 4999) $display("WR %0d %h", wn, wsig);
	end
end
always @(posedge clk) if (emu.reset_sys || !go) begin vn <= 0; vbl <= 0; end else begin vn <= (vn == 799999) ? 0 : vn + 1; vbl <= vn < 30000; end      // the HDMI side: 60 Hz
always @(posedge clk) if (bus[37]) waits <= waits + 1;
always @(posedge vclk) if (cep && go) begin
	vs_q <= vs; de_q <= de; rgb_q <= {r, g, b};
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) nonblack <= nonblack + 1; if ({r, g, b} != rgb_q) colours <= colours + 1; end
	if (de && !de_q) lines <= lines + 1;
	if (vs && !vs_q) begin
		fr <= fr + 1;
		$display("PIC frame %0d: %0d lines, %0d pixels, %0d not black, %0d changes, %0d of sprites, %0d DDR writes", fr, lines, pix, nonblack, colours, shaded, ndd);
		if (fr > 1 && (lines != 240 || CRT == 0 && pix != 240 * 256 || pix < 240 * 240)) fail("the picture's size");
		if (fr > 3 && (nonblack < 20000 || colours < 10000)) fail("the picture is empty");
		if (fr > 6 && BAD == 0 && shaded == 0) fail("no sprite in the picture");
		if (fr > 5 && ndd != (ROT == 0 && !bandit ? 0 : 240 * 256)) fail("the framebuffer's writes");
		if (fr > 8 && (fben != (ROT != 0 || bandit) || fbl)) fail("the framebuffer's enable");
		pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0; colours <= 0; shaded <= 0;
	end
end
// the DDR takes a write in 72 ns and more and is away for 2 us in every 20, the same in both builds; a read is answered after 0.6 us
reg [2:0] dn = 0; reg [10:0] ds = 0; reg [7:0] rq = 0; reg [28:0] ra = 0; int unsigned rds = 0;
always @(posedge clk) begin
	ds <= (ds == 1199) ? 11'd0 : ds + 11'd1; dn <= (dwe && !dbusy) ? 3'd4 : (dn != 0) ? dn - 3'd1 : 3'd0;
	dbusy <= dwe && !dbusy || dn > 1 || ds < 120;
	if (dwe && !dbusy && go) ndd <= ndd + 1;
	dready <= 0;
	if (drd && !dbusy) begin rq <= 36; ra <= dad; rds <= rds + 1; if (dad < 29'h06000000 || dad >= 29'h06000000 + SIZE / 8) fail("a DDR read outside the image"); end
	else if (rq != 0) begin rq <= rq - 8'd1; if (rq == 1) begin dready <= 1; for (int i = 0; i < 8; i++) ddo[8*i +: 8] <= file[(ra - 29'h06000000) * 8 + i]; end end
end
function automatic [15:0] ram(input [12:0] at); begin
`ifdef MISTER_DE25
	ram = {`G.memory.work_ram.u_hi.u_ram.u_mem.g_one.u_tdp.mem[at], `G.memory.work_ram.u_lo.u_ram.u_mem.g_one.u_tdp.mem[at]};
`else
	ram = {`G.memory.work_ram.u_hi.u_ram.mem[at], `G.memory.work_ram.u_lo.u_ram.mem[at]};
`endif
end endfunction

// ---- the made-up ROM: noise, and small programs. Mad Motor's program has the bits of each byte mixed; mixing twice gives the byte back
int pc;
function automatic [7:0] mix(input [7:0] v); mix = bandit ? v : {v[0], v[6], v[2], v[4], v[3], v[5], v[1], v[7]}; endfunction
task automatic w(input [15:0] v); img[pc] = mix(v[15:8]); img[pc+1] = mix(v[7:0]); pc += 2; endtask
task automatic l(input [31:0] v); w(v[31:16]); w(v[15:0]); endtask
task automatic a(input [15:0] op, input [31:0] v); w(op); l(v); endtask                                             // op and a long
task automatic mw(input [15:0] v, input [31:0] to); w(16'h33FC); w(v); l(to); endtask                                // move.w #v,to
task automatic br(input [15:0] op, input int to); w(op); w(16'(to - pc)); endtask                                    // bra.w, dbra
int base [0:9], mask [0:9], nr; int WORK, OBJ, CTL [0:2], LATCH, IO;
task automatic area(input int b, input int bytes); base[nr] = b; mask[nr] = bytes - 2; nr++; endtask
task automatic program_; int t;
	nr = 0;
	if (bandit) begin WORK = 'h318000; OBJ = 'h31C000; CTL[0] = 'h240000; CTL[1] = 'h246000; CTL[2] = 'h24C000; LATCH = 'h30C014; IO = 'h30C000;
		area('h310000, 'h800); area('h314000, 'h800); area('h244000, 'h2000); area('h24A000, 'h800); area('h24D000, 'h800); area('h242000, 'h800); area('h248000, 'h800); area('h24C800, 'h800); end
	else begin WORK = 'h3E0000; OBJ = 'h3E8000; CTL[0] = 'h180000; CTL[1] = 'h190000; CTL[2] = 'h1A0000; LATCH = 'h3FC004; IO = 'h3F8002;
		area('h3F0000, 'h800); area('h188000, 'h2000); area('h198000, 'h800); area('h1A4000, 'h1000); area('h184000, 'h800); end
	pc = 0; l(WORK + 'h3000); l(32'h400); for (int i = 2; i < 64; i++) l(i == 30 ? 32'h300 : i == 29 ? 32'h320 : 32'h340);
	pc = 'h300; a(16'h52B9, WORK + 'h2010); if (bandit) mw(16'h0000, 32'h30C018); w(16'h4E73);                       // level 6: the picture's
	pc = 'h320; a(16'h52B9, WORK + 'h2030); w(16'h4E73);                                                             // level 5: Bandit's 8751
	pc = 'h340; a(16'h52B9, WORK + 'h2020); w(16'h4E73);                                                             // any other: none may come
	pc = 'h400; w(16'h46FC); w(16'h2700); a(16'h203C, 32'h3A7C5E11); a(16'h263C, 32'h00010203); a(16'h2A3C, 0); a(16'h283C, 0);
	for (int i = 0; i < nr; i++) begin a(16'h41F9, base[i]); w(16'h323C); w(16'((mask[i] + 2) / 4 - 1)); t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); br(16'h51C9, t); end
	a(16'h41F9, OBJ); w(16'h323C); w(16'h01FF); t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); br(16'h51C9, t);     // the sprites' list
	if (bandit) mw(16'h0001, 32'h30C012);
	a(16'h41F9, WORK + 'h2000); w(16'h323C); w(16'h001F); w(16'h7000); t = pc; w(16'h20C0); br(16'h51C9, t);         // the counters: 0
	for (int i = 0; i < 3; i++) begin mw(16'h0000, CTL[i]); mw(16'h0001, CTL[i] + 6); mw(16'h0013 * (i + 1), CTL[i] + 'h10); mw(16'h0025, CTL[i] + 'h12); end
	mw(16'h000C, CTL[1]);                                                                                            // row and column scroll from the tables
	w(16'h46FC); w(16'h2000);
	t = pc; a(16'h52B9, WORK + 'h2000);
	a(16'h0684, 32'h1236); a(16'h0284, 32'h07FFE); w(16'h2244); w(16'hD651);                                         // a word of the ROM
	a(16'h0685, 32'h2346); a(16'h0285, 32'h01FFE); w(16'h2045); a(16'hD1FC, WORK); w(16'h3083); w(16'hD650); w(16'h1143); w(16'h0001); w(16'hD650);
	for (int i = 0; i < nr; i++) begin
		a(16'h0685, 32'h1346 + i * 'h122); w(16'h2005); a(16'h0280, mask[i]); w(16'h2040); a(16'hD1FC, base[i]);
		w(16'h3083); w(16'hD650); w(16'h1083); w(16'hD650);                                                          // a word and a byte there and back
	end
	w(16'h2005); a(16'h0280, 32'h7FE); w(16'h2040); a(16'hD1FC, OBJ); w(16'hD650);
	a(16'h33C3, CTL[0] + 'h10); a(16'hD679, IO); a(16'hD679, IO + 2); a(16'hD679, IO + 4);
	a(16'h3C39, WORK + 'h2002); w(16'h0246); w(16'h0003); w(16'h6600); w(16'h0008); a(16'h33C3, LATCH);               // every fourth turn a sound command
	if (bandit) begin a(16'h33C3, 32'h30C016); a(16'hD679, 32'h300010); a(16'hD679, 32'h300016); end
	br(16'h6000, t);
endtask
// a program that is so many bytes long, its first byte at an address of the sound image or of the 8751's
task automatic put(input int at, input int n, input [1023:0] c); for (int i = 0; i < n; i++) img[at + i] = c[8 * (n - 1 - i) +: 8]; endtask
task automatic sound_;
	if (bandit) begin
		img[SIZE_S + 'hFFFA] = 8'h00; img[SIZE_S + 'hFFFB] = 8'h81; img[SIZE_S + 'hFFFC] = 8'h00; img[SIZE_S + 'hFFFD] = 8'h80; img[SIZE_S + 'hFFFE] = 8'h0A; img[SIZE_S + 'hFFFF] = 8'h81;
		put(SIZE_S + 'h8000, 11, 88'h78D8A2FF9AA90085008501);                                                        // the 6502
		put(SIZE_S + 'h800B, 50, 400'hE601A50109208D0010A50045018D0110A501290F8D0008A5008D0108A501D00AA9818D0038A9108D0038A240CAD0FD4C0B80);
		put(SIZE_S + 'h8100, 11, 88'h48AD00308500E602684040);
	end else begin
		img[SIZE_S + 'h1FF6] = 8'h09; img[SIZE_S + 'h1FF7] = 8'hE1; img[SIZE_S + 'h1FF8] = 8'h00; img[SIZE_S + 'h1FF9] = 8'hE1; img[SIZE_S + 'h1FFE] = 8'h00; img[SIZE_S + 'h1FFF] = 8'hE0;
		put(SIZE_S, 39, 312'h78D4D8A2FF9AA9F85302A9805304A9885308A9905310A9985320A9A05340A90085008501850258);       // the HuC6280: its pages, then a register of each chip a turn
		put(SIZE_S + 39, 60, 480'hE601A50109208D0060A50045018D0160A501290F8D0040A5008D0140A501D014A9818D0080A9108D0080A9818D00A0A9208D00A0A240CAD0FD4C27E0);
		put(SIZE_S + 'h100, 10, 80'h48AD00C08500E6026840);
	end
	for (int s = 0; s < 2; s++) begin img[SIZE_S + 'h10000 + s * 'h20000 + 8] = 0; img[SIZE_S + 'h10000 + s * 'h20000 + 9] = 8'h04; img[SIZE_S + 'h10000 + s * 'h20000 + 10] = 0;
		img[SIZE_S + 'h10000 + s * 'h20000 + 11] = 0; img[SIZE_S + 'h10000 + s * 'h20000 + 12] = 8'hF0; img[SIZE_S + 'h10000 + s * 'h20000 + 13] = 0; end
endtask
reg [7:0] m51 [0:4095];
function automatic [23:0] word_at(input int b);                          // where the core puts the word at byte b of the image
	word_at = b < 'h80000 ? 24'(b / 2) : b < 'ha0000 ? 24'h400000 + 24'((b - 'h80000) / 2) : b < 'he0000 ? 24'h410000 + 24'((b - 'ha0000) / 2) : b < 'h160000 ? 24'h800000 + 24'((b - 'he0000) / 2) :
		24'hc00000 + 24'((b - 'h160000) / 2);
endfunction
task automatic image_in(input string how); int k, n; k = 0; n = 0;
	for (int i = 0; i < SIZE_S; i += 2) begin if (chip.mem[place(word_at(i)>>22, 22'(word_at(i)))] !== {img[i], img[i+1]}) k++; chip.mem[place(word_at(i)>>22, 22'(word_at(i)))] = 16'hDEAD; end
	for (int i = 0; i < 'h10000; i++) begin if (`G.audio.program_rom[i] !== img[SIZE_S + i]) n++; `G.audio.program_rom[i] = 8'hAA; end
	for (int i = 0; i < 'h20000; i++) begin if (`G.audio.sample1_rom[i] !== img[SIZE_S + 'h10000 + i] || `G.audio.sample2_rom[i] !== img[SIZE_S + 'h30000 + i]) n++; `G.audio.sample1_rom[i] = 8'hAA; `G.audio.sample2_rom[i] = 8'hAA; end
	$display("LOAD %s: %0d words of the SDRAM and %0d bytes of the block RAMs wrong", how, k, n); if (k + n != 0 || !emu.rom_loaded) fail("the loaded image");
endtask
initial begin int k, n; reg [31:0] x;
	void'($value$plusargs("rot=%d", ROT)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD)); void'($value$plusargs("crt=%h", CRT));
	bandit = $test$plusargs("bandit") != 0;
	x = 32'h1234567; for (int i = 0; i < SIZE; i++) begin x ^= x << 13; x ^= x >> 17; x ^= x << 5; img[i] = x[7:0]; end
	program_(); sound_();
	while (emu.reset_sys !== 1'b0 || $time < 1000000) @(posedge clk);
	while (emu.initializing) @(posedge clk);
	$display("TIME initialized at %0d", $time);
	repeat (5000) @(posedge clk);
	status(128'd1 | OPT);                                                     // the host holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	for (int i = 0; i < SIZE; i++) file[i] = img[i];
	if (BAD != 0) img[BAD] = ~img[BAD];
	if ($test$plusargs("full")) begin
		load(8'd0, SIZE); repeat (2000) @(posedge clk); image_in("over the link");
		from_ddr(); k = 0; while (!emu.rom_loaded && k < 60000000) begin @(posedge clk); k++; end
		repeat (100) @(posedge clk); image_in("from the DDR"); $display("DDR load: %0d reads of eight bytes, %0d clocks", rds, k); if (rds != SIZE / 8) fail("the DDR's reads");
		load(8'd0, SIZE);
		repeat (2000) @(posedge clk);
	end else begin
		if (bandit) begin
			m51 = '{default: 8'h00}; for (int i = 0; i < 31; i++) m51[i] = 8'(248'h75A0DFE580F475A0FFF58075A0BF75A0FF75A0FB75A0FF7F00DFFEDFFE80E1 >> (8 * (30 - i)));
			for (int i = 0; i < 4096; i++) `G.mcu.code_rom[i] = m51[i];
			emu.bandit = 1;
		end
		for (int i = 0; i < 'h80000; i += 2) begin chip.mem[place(2'd0, 22'(i >> 1))] = {img[i], img[i+1]}; chip.mv[place(2'd0, 22'(i >> 1))] = 1; end
		for (int i = 0; i < 'h10000; i++) `G.audio.program_rom[i] = img[SIZE_S + i];
		for (int i = 0; i < 'h20000; i++) begin `G.audio.sample1_rom[i] = img[SIZE_S + 'h10000 + i]; `G.audio.sample2_rom[i] = img[SIZE_S + 'h30000 + i]; end
		emu.rom_loader.rom_loaded = 1;
	end
	file[0] = 8'h7F; file[1] = 8'h4F; load(8'd254, 2);
	go = 1;
	status(OPT);
	while (fr < 3) @(posedge clk);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);                     // a pad: buttons and directions
	for (int i = 0; i < 3; i++) begin io_d <= (i == 0) ? 16'h02 : (i == 1) ? 16'h0035 : 16'h0; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0;
	while (fr < FRAMES) @(posedge clk);
	n = {ram(13'h1008), ram(13'h1009)};
	if (BAD == 0) begin
		if (emu.joystick_0 != 32'h35 || !bandit && emu.controls[7:0] != 8'hC5) fail("the pad");
		if (n < FRAMES - 4) fail("the picture's interrupts");
		if ({ram(13'h1000), ram(13'h1001)} < 100) fail("the main CPU's loop");
		if ({ram(13'h1010), ram(13'h1011)} != 0) fail("an interrupt that has no source");
		if (({ram(13'h1018), ram(13'h1019)} != 0) != bandit) fail("the 8751's interrupt");
		if (loud < 1000 || pcm < 100 || pmc < 10) fail("no sound");
		if (!emu.rom_loaded) fail("the ROM's flag");
		if (CRT != 0 && !emu.crt_active) fail("CRT Adjust is not at work");
`ifdef MISTER_FB
		$display("DDR users: queue over %b, line cut %b, frames dropped %0d; spool %b %b", emu.rotate_video.frame_overflow, emu.rotate_video.protocol_error, emu.rotate_video.dropped_frames, emu.rom_spool.protocol_error, emu.rom_spool.load_error);
		// a load ends anywhere in a line: upstream's flag for a cut line then stands, and only that frame may be dropped
		if (emu.rotate_video.frame_overflow || emu.rom_spool.protocol_error || emu.rom_spool.load_error) fail("the framebuffer's queue or the DDR's owner");
		if (emu.rotate_video.protocol_error && !$test$plusargs("full") || emu.rotate_video.dropped_frames > 1) fail("a frame of the turned picture");
`endif
	end
	$display("END %s, turn %0d, crt %h: %0d clocks run, %0d loops, %0d picture's and %0d 8751's interrupts, %0d writes to the sound chips, %0d sound commands, sound on %0d clocks", bandit ? "bandit" : "madmotor", ROT, CRT, runclk,
		{ram(13'h1000), ram(13'h1001)}, n, {ram(13'h1018), ram(13'h1019)}, pcm, pmc, loud);
	$display("CHIP %0d errors, %0d reads, %0d writes, %0d refreshes", c_err, c_rd, c_wr, c_ref);
`ifdef MISTER_DE25
	wrong += c_err;                                                          // the DE10's board has another chip
`endif
	if (wrong == 0) $display("PASS madmotor_emu"); else $display("FAIL madmotor_emu: %0d wrong", wrong);
	$finish;
end
endmodule
