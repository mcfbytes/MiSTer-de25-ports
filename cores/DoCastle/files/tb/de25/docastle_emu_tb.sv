// SPDX-License-Identifier: GPL-3.0-or-later
// The whole emu with the real hps_io, started as Main starts a released MRA of this core: the ROM set (index 0), the game's number (1),
// the DIP switches (254), all over the OCRAM download player; the options; the reset off; pads, pause, a reset from the menu.
// Built twice, with MISTER_DE25 and as the DE10 text: a signature of every clock from the start of the board on.
`timescale 1ns/1ps
module pll(input refclk, input rst, input clk_fab, input permit_cal, output outclk_0, output outclk_1, output outclk_2, output locked);
reg [5:0] n = 0; always @(posedge refclk) if (!locked) n <= n + 1'd1;   // the bench drives the reference at the core's own 49.152 MHz
assign outclk_1 = refclk, locked = &n, outclk_0 = 1'b0, outclk_2 = 1'b0;
endmodule
module docastle_emu_tb;
reg clk = 0; always #10.1725 clk = ~clk;
reg rst = 1; initial begin #4000 rst = 0; end
int FRAMES = 6, GAME = 0; bit [127:0] ST = 0; real TW = 37.0; string ROM = "rom.bin";
wire [2:0] FX = ST[69:67]; wire ROT = !ST[2];

wire [383:0] bus;
wire vclk, hs, vs, de, cep, fben, dclk, dwe, drd; wire [7:0] r, g, b, dbe, dbc; wire [1:0] sl; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi;
wire [12:0] ax, ay; reg dbusy = 0, osd = 0;
emu emu(.CLK_50M(clk),
`ifdef MISTER_DE25
	.PLL_UPCLK(clk), .PLL_UPLOCKED(1'b1),
`endif
	.RESET(rst), .HPS_BUS(bus), .CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
	.VGA_DE(de), .VGA_SL(sl), .VIDEO_ARX(ax), .VIDEO_ARY(ay), .AUDIO_L(al), .AUDIO_R(ar), .CLK_AUDIO(1'b0), .OSD_STATUS(osd),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(dbc), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(64'd0),
	.DDRAM_DOUT_READY(1'b0), .DDRAM_WE(dwe), .DDRAM_RD(drd));

// ---- the link: the download player's frames, and option, pad and upload words straight on the bus
reg w_v = 0, w_head = 0; reg [31:0] w_d = 0; wire a_go, own, hold, strobe; wire [3:0] sel; wire [15:0] din;
reg io_en = 0, fp_en = 0, io_st = 0; reg [15:0] io_d = 0;
hps_ocram_fplay #(.GAP(`GAP)) player(.clk_sys(clk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37]), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));
assign bus[31:16] = own ? din : io_d;
assign bus[33] = own ? strobe : io_st;
assign bus[34] = own ? sel[0] : io_en;
assign bus[35] = own ? sel[1] : fp_en;
assign bus[45:38] = 0;
assign bus[94:46] = 0;
int unsigned wrong = 0;
task automatic ck(input string what, input bit ok); $display("%s %s", ok ? "ok  " : "FAIL", what); if (!ok) wrong++; endtask
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 60000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] fw [0:257];
task automatic frame(input int n);
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (int j = 0; j < n; j += 2) entry(0, {(j + 1 < n) ? fw[j+1] : 16'd0, fw[j]});
endtask
reg [7:0] img [0:(1<<19)-1];
task automatic load(input [15:0] ix, input int size); int n;
	fw[0] = 16'h55; fw[1] = ix; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h00FF; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {8'd0, img[p+i]};
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
task automatic word(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); endtask
task automatic uio(input [15:0] op, input [127:0] v, input int n);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	word(op); for (int i = 0; i < n; i++) word(v[i*16 +: 16]);
	io_en <= 0; repeat (6) @(posedge clk);
endtask

// ---- the running machine, signed on every clock from its start on
longint unsigned sig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, dsig = 64'hcbf29ce484222325;
int unsigned n = 0, runclk = 0, loud = 0, pcm = 0, fr = 0, dots = 0, lit = 0, ndd = 0, whole = 0, nw = 0, sprdots = 0, waits = 0, stalls = 0, flips = 0;
real free_at = 0.0; reg go = 0, ddr_end = 0, w_q = 0, f_q = 0; wire on = !emu.core.machine_reset;
`define C emu.core
wire [127:0] cpu = {`C.main_cpu.cpu_addr, `C.main_cpu.cpu_dout, `C.main_cpu.cpu_din, `C.sub_cpu.cpu_addr, `C.sub_cpu.cpu_dout, `C.sub_cpu.cpu_din,
	`C.sprite_cpu.cpu_addr, `C.sprite_cpu.cpu_dout, `C.sprite_cpu.cpu_din, `C.main_wait, `C.sub_irq_n, `C.main_irq_n, `C.cf_irq_req, `C.flipscreen,
	`C.watchdog_reset, emu.pause_cpu, 9'd0};
wire [127:0] vid = {`C.video.render_state, `C.video.scan_index, `C.video.line_gfx_addr, `C.h_count_debug_wire, `C.v_count_debug_wire, `C.sprite_gfx_q, `C.char_q,
	`C.ce_pix_r ? {emu.r, emu.g, emu.b} : 24'd0, emu.hs, emu.vs, emu.hblank, emu.vblank, `C.video.line_overrun, emu.joys_to_core, emu.joys2_to_core, 22'd0};
wire [79:0] pic = {cep & de ? {r, g, b} : 24'd0, hs, vs, de, cep, sl, ax, ay, 24'd0};
wire [63:0] snd = {al, `C.psg_audio, `C.adpcm_sound, `C.adpcm_rom_addr, 4'd0};
always @(posedge clk) begin
	n <= n + 1;
	if (on && !go) begin go <= 1; $display("SIG start %0d", n); end
	if (go) begin
		runclk <= runclk + 1;
		sig  <= (sig ^ cpu[63:0] ^ {cpu[64 +: 32], cpu[96 +: 32]}) * 64'h100000001b3 + (sig >> 47);
		vsig <= (vsig ^ pic[63:0] ^ {pic[79:64], 48'd0} ^ vid[63:0] ^ {vid[64 +: 32], vid[96 +: 32]}) * 64'h100000001b3 + (vsig >> 47);
		asig <= (asig ^ snd) * 64'h100000001b3 + (asig >> 47);
		if (al != 0) loud <= loud + 1; if (`C.adpcm_sound != 0) pcm <= pcm + 1;
		if (`C.ce_pix_r && !emu.hblank && !emu.vblank && `C.video.use_sprite) sprdots <= sprdots + 1;
		w_q <= `C.main_wait; if (`C.main_wait && !w_q) waits <= waits + 1; if (`C.psg_ready_debug != 4'hF) stalls <= stalls + 1;
		f_q <= `C.flipscreen; if (`C.flipscreen != f_q) flips <= flips + 1;
		if (runclk % 50000 == 0) $display("SIG %0d %h %h %h", runclk, sig, vsig, asig);
	end
end
longint unsigned psig = 64'hcbf29ce484222325; int unsigned nd = 0, bfr = 0; reg bvq = 0;      // DOT: the dots from the board's fourth frame on
reg vq = 0, cut = 0; int WANT; initial begin #1000; WANT = FX == 0 ? 46080 : FX == 1 ? 184320 : 92160; void'($value$plusargs("dots=%d", WANT)); end
always @(posedge vclk) if (go) begin
	vq <= vs; if (!on) cut <= 1;
	bvq <= emu.vs; if (emu.vs && !bvq) bfr <= bfr + 1;
	if (cep && de && bfr > 3) begin nd <= nd + 1; psig <= (psig ^ {r, g, b}) * 64'h100000001b3 + (psig >> 47); if (nd % 20000 == 19999) $display("DOT %0d %h", nd, psig); end
	if (cep && de) begin dots <= dots + 1; if ({r, g, b} != 0) lit <= lit + 1; end
	if (vs && !vq) begin
		fr <= fr + 1; $display("PIC frame %0d: %0d dots, %0d lit, %0d DDR writes", fr, dots, lit, ndd);
		if (fr > 2 && !cut && on && !ddr_end) begin whole <= whole + 1; if (int'(dots) != WANT && WANT != 0 || lit < 1000) begin wrong <= wrong + 1; $display("     dots"); end
			if (ndd != (ROT ? dots : 0)) begin wrong <= wrong + 1; $display("     DDR writes lost"); end end
		dots <= 0; lit <= 0; ndd <= 0; cut <= 0;
	end
end
// the DDR port takes a word in TW ns, and nothing for 2 us of every 20; a held word must not change. The DE10's text writes without looking at BUSY
reg was = 0; reg [100:0] held; int unsigned moved = 0;
always @(posedge dclk) begin
	if (dwe && !dbusy) begin
		if (!(vs && !vq)) ndd <= ndd + 1; free_at = ((free_at > $realtime - 20.3) ? free_at : $realtime) + TW;
		if (!ddr_end) begin nw <= nw + 1; dsig <= (dsig ^ ddi ^ {dad, 27'd0, dbe}) * 64'h100000001b3 + (dsig >> 47); if (nw % 20000 == 0) $display("DDR %0d %h", nw, dsig); end
	end
`ifdef MISTER_DE25
	if (was && on && {dwe, dad, ddi, dbe[7:1]} !== held) moved <= moved + 1;
	was <= dwe & dbusy; held <= {dwe, dad, ddi, dbe[7:1]};
	dbusy <= ($realtime + 20.3 < free_at) || ($rtoi($realtime) % 20000) < 2000;
`endif
end

// ---- each pad button alone: {joys, joys2, buttons, system}, active high here. The two sticks of the soccer games go to joys (right) and joys2 (left)
wire SOC = GAME == 7 || GAME == 8;
wire [31:0] ports = ~{emu.joys_to_core, emu.joys2_to_core, emu.game_buttons, emu.game_system};
function automatic [31:0] want(input int j, input int b);
	automatic bit [7:0] st = 0; want = 0;
	if (b < 4) begin st[b == 0 ? 0 : b == 1 ? 2 : b == 2 ? 3 : 1] = 1; if (j) st = st << 4; want = SOC ? {8'd0, st, 16'd0} : {st, 24'd0}; end   // R L D U on the pad, R U L D in the game
	else case (b)
		4: want[8 + (j ? 4 : 0)] = 1; 5: want[9 + (j ? 4 : 0)] = 1; 6: want[11] = 1; 7: want[15] = 1; 8: want[5] = 1; 9: want[4] = 1; 10: want[1] = 1; 16: want[2] = 1;
		13: want[24 + (j ? 4 : 0)] = SOC; 14: want[25 + (j ? 4 : 0)] = SOC; 12: want[26 + (j ? 4 : 0)] = SOC; 15: want[27 + (j ? 4 : 0)] = SOC;
		default: ; endcase
endfunction
initial begin int fd, size, k, bad, fs; bit [47:0] a; bit held_ok;
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("st=%h", ST)); void'($value$plusargs("tw=%f", TW)); void'($value$plusargs("rom=%s", ROM)); void'($value$plusargs("game=%d", GAME));
	repeat (400) @(posedge clk);
	uio(16'h1E, 128'd1, 8);
	fd = $fopen(ROM, "rb"); size = $fread(img, fd); $fclose(fd);
	ck("the ROM set has the released MRA files' length, 48400 hex", size == 'h48400); load(16'd0, size);
	img[0] = 8'(GAME); load(16'd1, 1); img[0] = 8'hDF; img[1] = 8'h5A; load(16'd254, 2);
	uio(16'h1E, ST | 128'd1, 8); repeat (1000) @(posedge clk);
	ck("loaded, and the board waits", `C.game_id_loaded && `C.game_id == 8'(GAME) && `C.profile_valid && !on);
	uio(16'h1E, ST, 8);
	k = 0; while (!on && k < 20000) begin @(posedge clk); k++; end
	ck("the board starts", on); ck("the DIP switches", {emu.sw[0], emu.sw[1]} == 16'hDF5A);
	while (bfr < 3) @(posedge clk);      // by the board's own frames: the CRT offsets move the scaler's
	bad = 0;
	for (int i = 0; i < 34; i++) if (i % 17 != 11) begin
		if (!$test$plusargs("nopad")) uio(i > 16 ? 16'h03 : 16'h02, 128'd1 << (i % 17), 2);
		repeat (300) @(posedge clk);
		if (ports !== want(i / 17, i % 17)) begin bad++; $display("     pad %0d bit %0d: ports %h, not %h", i / 17, i % 17, ports, want(i / 17, i % 17)); end
		uio(i > 16 ? 16'h03 : 16'h02, 128'd0, 2);
	end
	ck($sformatf("each pad button on its own port bit, %0d of 32 wrong", bad), bad == 0 && ports == 0);
	uio(16'h02, 128'h800, 2); repeat (300) @(posedge clk); a = {`C.main_cpu.cpu_addr, `C.sub_cpu.cpu_addr, `C.sprite_cpu.cpu_addr}; held_ok = emu.pause_cpu; uio(16'h02, 128'h0, 2);
	repeat (20000) begin @(posedge clk); if ({`C.main_cpu.cpu_addr, `C.sub_cpu.cpu_addr, `C.sprite_cpu.cpu_addr} != a) held_ok = 0; end
	uio(16'h02, 128'h800, 2); uio(16'h02, 128'h0, 2); repeat (300) @(posedge clk);
	ck("the pause button stops the three CPUs and lets them go", held_ok && !emu.pause_cpu);
	osd <= 1; repeat (300) @(posedge clk); held_ok = emu.pause_cpu; osd <= 0; repeat (300) @(posedge clk); ck("an open menu pauses", held_ok && !emu.pause_cpu);
	fs = bfr; while (bfr < fs + FRAMES) @(posedge clk);
	ddr_end = 1;
	uio(16'h1E, ST | 128'd1, 8); repeat (20000) @(posedge clk); ck("the menu's reset stops the board", !on);
	k = int'(waits); uio(16'h1E, ST, 8); repeat (1500000) @(posedge clk); ck("and it starts again", on && waits > k);
	ck($sformatf("%0d waits of the main CPU, %0d clocks of sound chip waits, %0d flips, no watchdog", waits, stalls, flips), waits > 100 && stalls > 1000 && flips > 0 && !`C.watchdog_reset);
	ck($sformatf("%0d dots from sprites, no line late", sprdots), sprdots > 5000 && !`C.video.line_overrun);
	ck($sformatf("sound: on for %0d of %0d clocks, samples for %0d", loud, runclk, pcm), loud > runclk / 10 && (pcm > runclk / 10) == SOC);
	ck($sformatf("%0d whole frames, picture and DDR writes counted", whole), whole > 1);
	ck("the picture is turned as the menu says", fben === ROT);
`ifdef MISTER_DE25
	ck($sformatf("a DDR write is held while the port is busy, %0d changed", moved), moved == 0);
	ck("no dot of the turned picture lost", !emu.screen_rotate.wq_lost);
	ck("the SDRAM pins are at rest", {emu.SDRAM_CKE, emu.SDRAM_CLK, emu.SDRAM_nCS} === 3'b001);
`endif
	$display("%s docastle_emu, %0d clocks run", wrong == 0 ? "PASS" : "FAIL", runclk); $finish; forever @(posedge clk);
end
endmodule
