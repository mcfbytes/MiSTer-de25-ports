// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/dec8_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, the strict SDRAM chip and a made-up image
// (dec8_prog.py). Built twice, with MISTER_DE25 and without it: the signatures must agree.
`timescale 1ps/1ps
`ifndef MISTER_DE25
module pll(input refclk, rst, output outclk_0, outclk_1, outclk_2, locked);
assign outclk_2 = outclk_0;
de25_pll_core p(.refclk(refclk), .rst(rst), .outclk_0(outclk_0), .outclk_1(outclk_1), .locked(locked));
endmodule
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout, oe_out);
assign dataout = outclock ? datain_h : datain_l;
assign oe_out = oe;
endmodule
`endif
// 48 MHz twice, the second at the phase of de25/core_mhz (the DE10 text does not use it). The DE10 text locks two clocks later: it
// lacks the two flops on the lock.
module de25_pll_core(input refclk, rst, output reg outclk_0, outclk_1, output reg locked);
localparam integer H = 10416;
integer n = 0;
initial begin outclk_0 = 0; locked = 0; forever begin #H outclk_0 = 1; n = n + 1; locked = n >= `LOCK; #H outclk_0 = 0; end end
initial begin outclk_1 = 0; #(H + `PHASE); forever begin outclk_1 = 1; #H outclk_1 = 0; #H; end end
endmodule

module dec8_emu_tb;
localparam integer FULL = 'h208000;
int unsigned M = 0, OPTS = 0, FRAMES = 20, BAD = 0, ALL = 0, Q = 0;     // the machine; the OSD's status bits 0-31
// the scores: no saved file; a second reset in the middle of a compare; a mask in the table; the module as it was before its fix
int unsigned NOFILE = 0, AGAIN = 0, MASK = 0, BROKEN = 0;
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
wire ctl_oe = emu.board.u_sdram.dq_oe_io[0];
assign DQ = (dqoe && !ctl_oe) ? dqo : 16'hzzzz;
`ifdef MISTER_DE25
dec8_sdram_model #(.DI(3000), .NREF(`NREF)) chip
`else
dec8_sdram_model #(.STRICT(0), .KEEP(1), .DI(3000)) chip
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
wire [127:0] OPT = 128'(OPTS);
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
reg [7:0] img [0:FULL-1], file [0:255], save_ [0:47];
// a download of index IX: SIZE bytes for the addresses from FROM on, out of the image or, for the small ones, out of file
task automatic load(input [7:0] ix, input int from, input int size, input int whole); int n;
	dat[0] = 16'h55; dat[1] = {8'd0, ix}; frame(2);
	dat[0] = 16'h53; dat[1] = 16'h0001; dat[2] = from[15:0]; dat[3] = {5'd0, from[26:16]}; frame(whole != 0 ? 2 : 4);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;                                   // a byte in each 16-bit word
		dat[0] = 16'h54; for (int i = 0; i < n; i++) dat[i+1] = {8'd0, ix == 0 ? img[from+p+i] : file[p+i]};
		frame(n + 1);
	end
	dat[0] = 16'h53; dat[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
	while (bus[37]) @(posedge clk);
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
function automatic [7:0] word(input int a); reg [15:0] v;                // a byte of the image, the same in both banks that hold it
	v = a < 'h100000 ? chip.mem[a >> 1] : chip.mem[(1 << 20) + ((a - 'h100000) >> 1)];
	if (v !== (a < 'h100000 ? chip.mem[(3 << 20) + (a >> 1)] : chip.mem[(2 << 20) + ((a - 'h100000) >> 1)])) word = 8'hxx; else word = a[0] ? v[7:0] : v[15:8];
endfunction

// ---- the running machine, signed on every clk_sys from the moment the CPUs may go
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, msig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, nonblack = 0, pix = 0, lines = 0, fr = 0, ndd = 0, loud = 0, colours = 0, faults = 0; reg vs_q = 0, de_q = 0, go = 0;
reg [23:0] rgb_q = 0;
`define B emu.board
`define S emu.board.u_sys
wire [255:0] now = {`S.m_a, `S.m_do, `S.m_di, `S.m_rnw, `S.cen_E, `S.s_a, `S.s_do, `S.s_di, `S.s_rnw, `S.m_irqn, `S.m_firqn, `S.m_nmin, `S.s_irqn, `S.int1, `S.mcu_wr, `S.mcu_wa, `S.mcu_wd,
	`S.u_snd.A, `S.u_snd.dout, `S.u_snd.din, `S.u_snd.rd, `S.u_snd.wr, `S.u_snd.irq, `S.u_snd.nmi, `B.prom_req, `B.prom_ok, `B.srom_req, `B.srom_ok, `B.rom_req, `B.rom_gnt, `B.rom_rv, `B.rom_addr,
	emu.r, emu.g, emu.b, emu.hs, emu.vs, emu.de, emu.ce_pix, emu.hs_req, emu.hs_ack};
wire [63:0] masked = {dbe[7] ? ddi[63:32] : 32'd0, dbe[0] ? ddi[31:0] : 32'd0};
reg vs_c = 0; longint unsigned wsig = 64'hcbf29ce484222325; int unsigned wn = 0, vn = 0;
wire live = go && `B.core_run;                                    // the machine starts at the raster's own place
always @(posedge clk) if (live) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[127:64] << 1} ^ {now[191:128] << 2} ^ {now[255:192] << 3}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);     // the core's outputs, after all its video modules
	if (al != 0) loud <= loud + 1;
	if (runclk % 100000 == 0) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
	if (vs && !vs_c) $display("FB %0d %b %h %0d %0d %0d %0d %b", runclk, fben, fbase, fw, fh, fst, ffm, fbl);
	vs_c <= vs;
	if (dwe && !dbusy) begin                                                 // the framebuffer's words in their order, not their clocks
		wsig <= (wsig ^ {dad, dbe, 27'd0} ^ masked) * 64'h100000001b3 + (wsig >> 47); wn <= wn + 1;
		if (wn % 5000 == 4999) $display("WR %0d %h", wn, wsig);
	end
	if (emu.rotation_overflow) if (faults == 0) begin faults <= 1; fail("the rotation's queue ran over"); end
end
always @(posedge clk) if (!live) begin vn <= 0; vbl <= 0; end else begin vn <= (vn == 799999) ? 0 : vn + 1; vbl <= vn < 30000; end      // the HDMI side: 60 Hz
always @(posedge clk) if (bus[37]) waits <= waits + 1;
wire TURNED = !OPTS[2];
int unsigned W, L; always_comb begin W = OPTS[5:3] == 1 ? 512 : 256; L = OPTS[5:3] == 0 ? 240 : 480; end
always @(posedge vclk) if (cep && live) begin
	vs_q <= vs; de_q <= de; rgb_q <= {r, g, b};
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) nonblack <= nonblack + 1; if ({r, g, b} != rgb_q) colours <= colours + 1; end
	if (de && !de_q) lines <= lines + 1;
	if (vs && !vs_q) begin
		fr <= fr + 1;
		$display("PIC frame %0d: %0d lines, %0d pixels, %0d not black, %0d changes, %0d DDR writes", fr, lines, pix, nonblack, colours, ndd);
		if (fr > Q + 1 && (lines != L || pix != L * W)) fail("the picture's size");
		if (fr > Q + 13 && (nonblack < 20000 || colours < 10000)) fail("the picture is empty");
		if (fr > Q + 6 && ndd != (TURNED ? L * W : 0)) fail("the framebuffer's writes");
		if (fr > Q + 9 && (fben != TURNED || fbl)) fail("the framebuffer's enable");
		pix <= 0; lines <= 0; nonblack <= 0; ndd <= 0; colours <= 0;
	end
end
// the DDR: a write takes 72 ns and more, a read is answered after some 500 ns; the same on both boards' builds
int unsigned dwait = 0; reg [28:0] rad; reg dpend = 0; reg [7:0] dn = 0;
always @(posedge clk) begin
	dn <= dn + 8'd1; dbusy <= dn[1:0] == 0; dready <= 0;
	if (dwe && !dbusy && go) ndd <= ndd + 1;
	if (drd && !dbusy) begin dpend <= 1; rad <= dad; dwait <= 20 + dn[3:0]; end
	if (dpend) begin if (dwait == 0) begin dpend <= 0; dready <= 1; for (int k = 0; k < 8; k++) ddo[8*k +: 8] <= 8'd0; end else dwait <= dwait - 1; end
end
function automatic [7:0] ram(input [13:0] at); ram = `S.wram[at]; endfunction

`define E emu.hiscores.engine
// what the work RAM must hold at 0190 + i: the saved file, or without one the program's own table (dec8_prog.py copies it from B000)
function automatic [7:0] wanted(input int i);
	if (NOFILE == 0 && BROKEN == 0) wanted = i < 48 ? save_[i] : save_[i - 8];
	else wanted = i == 0 ? 8'h41 : i == 39 ? 8'h50 : i == 48 ? 8'h11 : i == 55 ? 8'h22 : img['hB000 + i];
endfunction
// a reset stops all that the scores' module has under way
int unsigned held = 0;
always @(posedge clk) begin
	held <= emu.reset ? held + 1 : 0;
	if (held > 2 && (emu.hs_pause || emu.hs_req || emu.hs_upload_req || `E.ram_write || `E.state != 5'd30)) if (faults < 2) begin faults <= 2; fail("the scores' module at work in a reset"); end
end

initial begin int k, n; string f;
	void'($value$plusargs("nofile=%d", NOFILE)); void'($value$plusargs("again=%d", AGAIN)); void'($value$plusargs("mask=%d", MASK)); void'($value$plusargs("broken=%d", BROKEN));
	void'($value$plusargs("m=%d", M)); void'($value$plusargs("opts=%h", OPTS)); void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("bad=%d", BAD)); void'($value$plusargs("all=%d", ALL));
	void'($value$plusargs("rom=%s", f)); n = $fopen(f, "rb"); if ($fread(img, n) != FULL) begin $display("FAIL no image"); $finish; end
	while (!`B.sd_ready) @(posedge clk);
	$display("TIME the SDRAM is ready at %0d", $time);
	repeat (9000) @(posedge clk);
	status(128'd1 | OPT);                                                     // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	// as in the MRA: the machine (1), the image (0), the scores' table (3) and file (4), the DIP switches (254)
	file[0] = 8'(M); load(8'd1, 0, 1, 1);
	if (ALL != 0) load(8'd0, 0, FULL, 1);
	else begin                                                                // what goes to block RAMs, and the start of each kind; the rest by hand
		load(8'd0, 'h08000, 'h800, 0); load(8'd0, 'h68000, 'h8000, 0); load(8'd0, 'h80000, 'h1000, 0); load(8'd0, 'h100000, 'h800, 0);
		for (int i = 'h8000; i < 'h8800; i++) if (word(i) !== img[i]) fail("a byte of the program");
		for (int i = 'h100000; i < 'h100800; i++) if (word(i) !== img[i]) fail("a byte of the graphics");
		for (int i = 0; i < FULL; i += 2) if (i < 'h100000) begin chip.mem[i >> 1] = {img[i], img[i+1]}; chip.mem[(3 << 20) + (i >> 1)] = {img[i], img[i+1]}; end
			else begin chip.mem[(1 << 20) + ((i - 'h100000) >> 1)] = {img[i], img[i+1]}; chip.mem[(2 << 20) + ((i - 'h100000) >> 1)] = {img[i], img[i+1]}; end
	end
	for (int i = 0; i < FULL; i++) if (word(i) !== img[i]) fail("a byte of the image in the SDRAM");
	for (int i = 0; i < 'h8000; i++) if (`S.u_snd.rom[i] !== img['h68000 + i]) fail("a byte of the sound program");
	for (int i = 0; i < 'h1000; i++) if (`S.u_mcu.rom[i] !== img['h80000 + i]) fail("a byte of the 8051's program");
	if (led) fail("the download's lamp");
	if (BAD != 0) begin chip.mem[BAD >> 1] = ~chip.mem[BAD >> 1]; chip.mem[(3 << 20) + (BAD >> 1)] = ~chip.mem[(3 << 20) + (BAD >> 1)]; end
	// one write only, as in the MRAs: with two, the restored bytes were wrong here (de25/NOTES.md)
	// the scores' table: eight waits, a mask of 0 or 8 bytes, two entries: 0190, 40 bytes, 41..50; 01C0, 8 bytes, 11..22
	for (int i = 0; i < 40; i++) file[i] = 0;
	{file[2], file[3], file[4], file[5], file[7], file[9], file[11], file[12], file[13], file[14]} = 80'h01_02_12_34_03_04_01_01_05_05;
	k = MASK != 0 ? 24 : 16; if (MASK != 0) begin file[15] = 8; for (int i = 16; i < 24; i++) file[i] = 8'hA5; end
	file[k+2] = 1;  file[k+3] = 8'h90;  file[k+5] = 40;  file[k+6] = 8'h41;  file[k+7] = 8'h50;
	file[k+10] = 1; file[k+11] = 8'hC0; file[k+13] = 8;  file[k+14] = 8'h11; file[k+15] = 8'h22;
	load(8'd3, 0, k + 16, 1);
	for (int i = 0; i < 48; i++) save_[i] = 8'(i * 7 + 3);
	for (int i = 0; i < 48; i++) file[i] = save_[i];
	if (NOFILE == 0) load(8'd4, 0, 48, 1);
	file[0] = 8'hCF; file[1] = 8'h7F; load(8'd254, 0, 2, 1);
	if ({`B.dsw1, `B.dsw0} != 16'h7FCF || emu.machine != 4'(M)) fail("the DIP switches or the machine");
	go = 1;
	status(OPT);
	if (BROKEN != 0) begin if (emu.hs_configured) fail("a table taken by the module before its fix"); end
	else begin
		if (!emu.hs_configured) fail("the scores' table");
		if ({`E.START_WAIT, `E.CHECK_WAIT, `E.CHECK_HOLD, `E.WRITE_HOLD, `E.WRITE_REPEATCOUNT, `E.WRITE_REPEATWAIT, `E.ACCESS_PAUSEPAD, `E.CHANGEMASK}
			!= {32'h0102, 16'h1234, 16'd3, 16'd4, 16'd1, 16'h0105, 8'd5, MASK != 0 ? 8'd8 : 8'd0}) fail("the table's first 16 bytes");
		if (MASK != 0 && `E.change_mask[63:0] != {8{8'hA5}}) fail("the table's mask");
		if (`E.total_entries != 1) fail("the number of entries");
	end
	while (fr < 3) @(posedge clk);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);                     // a pad: buttons and directions
	for (int i = 0; i < 3; i++) begin io_d <= (i == 0) ? 16'h02 : (i == 1) ? 16'h0035 : 16'h0; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0;
	while (fr < FRAMES) @(posedge clk);
	if (AGAIN != 0) begin                                                    // a reset while the open menu has a compare under way
		osd = 1; k = 0; while (!(`E.extracting_dump && `E.reading_scores && emu.hs_pause) && k < 200000) begin @(posedge clk); k++; end
		if (k == 200000) fail("no compare to stop");
		status(128'd1 | OPT); repeat (5000) @(posedge clk); osd = 0; repeat (5000) @(posedge clk);
		Q = fr; status(OPT);
		while (fr < Q + FRAMES) @(posedge clk);
	end
	if (BAD == 0) begin
		if (emu.joystick_0 != 32'h35) fail("the pad");
		if (ram(14'h11A) == 0) fail("the main CPU does not run");
		if (ram(14'h111) < 8'(FRAMES - 13)) fail("the main CPU's vertical blanks");
		if (M < 2 && ram(14'h113) < 2) fail("the main CPU's IRQ");
		if (M == 0 && (ram(14'h117) < 2 || ram(14'h211) < 8'(FRAMES - 13) || ram(14'h213) < 2 || ram(14'h21A) == 0)) fail("the sub CPU, or an interrupt from the 8051");
		if ({ram(14'h114), ram(14'h115)} == 0) fail("no answer from the 8051");
		if (`S.u_snd.ram[8'h20] == 0 || `S.u_snd.ram[8'h21] == 0 || `S.u_snd.ram[8'h13] + `S.u_snd.ram[8'h12] == 0) fail("the sound CPU's interrupts");
		if (loud < 1000) fail("no sound");
		if (`S.cpu_clock_fault || `S.m_rom_overrun || `S.s_rom_overrun) fail("a CPU's clock stopped");
		for (int i = 0; i < 40; i++) if (i != 10 && ram(14'h190 + 14'(i)) !== wanted(i)) fail("the saved scores in the work RAM");
		for (int i = 0; i < 8; i++) if (ram(14'h1C0 + 14'(i)) !== wanted(48 + i)) fail("the second entry of the saved scores");
		osd = 1;                                                             // the menu opens: the core offers its scores
		k = 0; while (!emu.hs_upload_req && k < 2000000) begin @(posedge clk); k++; end
		$display("SAVE asked for: %0d, after %0d clocks", emu.hs_upload_req, k);
		if (BROKEN != 0) begin if (emu.hs_upload_req) fail("a save asked for by the module before its fix"); end
		else if (!emu.hs_upload_req) fail("no save asked for"); else begin
			go = 0; save(8'd4, 48);
			for (int i = 0; i < 48; i++) if (got[i] !== ram(i < 40 ? 14'h190 + 14'(i) : 14'h1C0 + 14'(i - 40))) fail("a byte of the scores read back");
			if (got[10] === wanted(10)) fail("the program's own score is not in the file");
		end
	end
	$display("END machine %0d options %h: %0d clocks run, %0d waits, counters %0d %0d %0d, sub %0d %0d, sound %0d %0d, %0d SDRAM reads, %0d refreshes, sound on %0d clocks, late lines %0d, ROM waits %0d, unmapped %0d", M, OPTS, runclk, waits,
		ram(14'h111), ram(14'h113), ram(14'h117), ram(14'h211), ram(14'h213), `S.u_snd.ram[8'h20], `S.u_snd.ram[8'h21], chip.reads, chip.refreshes, loud, `B.o_dbg_overruns, `B.o_dbg_prom_late, `B.o_dbg_unmapped);
	if (wrong + chip.errors == 0) $display("PASS dec8_emu machine %0d options %h", M, OPTS); else $display("FAIL dec8_emu machine %0d options %h: %0d wrong, %0d chip errors", M, OPTS, wrong, chip.errors);
	$finish;
end
endmodule
