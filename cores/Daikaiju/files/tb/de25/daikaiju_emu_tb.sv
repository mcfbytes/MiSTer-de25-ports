// SPDX-License-Identifier: GPL-3.0-or-later
// The whole emu with the real hps_io, started as Main starts it from the released MRA: the ROMs at indexes 0 to 7 and the DIP
// switches over the OCRAM download player, the options, pads, a score saved, a score file loaded and restored after a reset.
// daikaiju_prog.py's programs run on both Z80s and the 6805. Built twice, with MISTER_DE25 and as the DE10 text: a signature of
// every clock from the end of the first reset on. What a CPU reads is signed when the CPU takes it, the DDR writes in their order.
`timescale 1ns/1ps
module pll(input refclk, input rst, output outclk_0, output locked);     // 48 MHz
reg c = 0; always #10.417 c = ~c;
reg l = 0; initial #3000 l = 1;
assign outclk_0 = c, locked = l;
endmodule
`ifdef MISTER_DE25
`define WORK(a) emu.main_board.main_z80.u_sysz80_nvram.u_ram.u_dual.ram.mem[a]
`else
`define WORK(a) emu.main_board.main_z80.u_sysz80_nvram.u_ram.u_dual.u_ram.mem[a]
`endif
module daikaiju_emu_tb;
reg c50 = 0; always #10 c50 = ~c50;
wire clk = emu.clk_sys;
reg rst = 1; initial begin #4000 rst = 0; end
int FX = 0, ORI = 0, SPEED = 0, FRAMES = 2, CRT = 0; real TW = 37.0; string ROMS = ".";

wire [383:0] bus;
wire vclk, hs, vs, de, cep, fben, dclk, dwe, drd; wire [7:0] r, g, b, dbe, dbc; wire [1:0] sl; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi;
wire [12:0] ax, ay; wire dbusy; reg blocked = 0; wire [11:0] fbw, fbh; wire [31:0] fbb; wire [13:0] fbs; wire led;
reg vbl = 0;
emu emu(.CLK_50M(c50), .RESET(rst), .HPS_BUS(bus), .CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
	.VGA_DE(de), .VGA_SL(sl), .VIDEO_ARX(ax), .VIDEO_ARY(ay), .AUDIO_L(al), .AUDIO_R(ar), .CLK_AUDIO(1'b0), .OSD_STATUS(1'b0),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0), .LED_USER(led),
	.FB_EN(fben), .FB_WIDTH(fbw), .FB_HEIGHT(fbh), .FB_BASE(fbb), .FB_STRIDE(fbs), .FB_VBL(vbl), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(dbc), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(64'd0),
	.DDRAM_DOUT_READY(1'b0), .DDRAM_WE(dwe), .DDRAM_RD(drd));

// ---- the link: the download player's frames, and option and pad words straight on the bus
reg w_v = 0, w_head = 0; reg [31:0] w_d = 0; wire a_go, own, hold, strobe; wire [3:0] sel; wire [15:0] din;
reg io_en = 0, fio_en = 0, io_st = 0; reg [15:0] io_d = 0;
hps_ocram_fplay #(.GAP(`GAP)) player(.clk_sys(clk), .hen_s(1'b1), .w_v(w_v), .w_head(w_head), .w_d(w_d), .a_go(a_go), .a_d(),
	.rest(), .l_dout(16'd0), .l_busy(1'b0), .l_wait(bus[37]), .own(own), .hold(hold), .sel(sel), .strobe(strobe), .din(din));
assign bus[31:16] = own ? din : io_d;
assign bus[33] = own ? strobe : io_st;
assign bus[34] = own ? sel[0] : io_en;
assign bus[35] = own ? sel[1] : fio_en;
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
task automatic load(input [15:0] ix, input string name); int n, size, fd;
	fd = $fopen({ROMS, "/", name}, "rb"); size = $fread(img, fd); $fclose(fd);
	if ($test$plusargs("short") && ix == 0) size = size - 2;
	fw[0] = 16'h55; fw[1] = ix; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h00FF; frame(2);
	for (int p = 0; p < size; p += 2 * n) begin
		n = (size - p > 512) ? 256 : (size - p) / 2;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {img[p+2*i+1], img[p+2*i]};
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
// a file read back over the serial link, as Main saves one: got[] is what each data word answers
reg [15:0] got [0:255];
task automatic fword(input [15:0] w, output [15:0] a); io_d <= w; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); a = bus[15:0]; endtask
task automatic upload(input [15:0] ix, input int words); reg [15:0] a;
	@(posedge clk) fio_en <= 1; repeat (3) @(posedge clk); fword(16'h55, a); fword(ix, a); fio_en <= 0; repeat (6) @(posedge clk);
	fio_en <= 1; repeat (3) @(posedge clk); fword(16'h53, a); fword(16'h00AA, a); fio_en <= 0; repeat (6) @(posedge clk);
	fio_en <= 1; repeat (3) @(posedge clk); fword(16'h54, a); for (int i = 0; i < words; i++) fword(0, got[i]); fio_en <= 0; repeat (6) @(posedge clk);
	fio_en <= 1; repeat (3) @(posedge clk); fword(16'h53, a); fword(16'h0000, a); fio_en <= 0; repeat (6) @(posedge clk);
endtask
task automatic uio(input [15:0] op, input [127:0] v, input int n);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i <= n; i++) begin io_d <= (i == 0) ? op : v[(i-1)*16 +: 16]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask

// ---- the running machine, signed on every clock from the end of the first reset on
`define M emu.main_board
`define S emu.sound_board
`define U emu.mcu_board
longint unsigned sig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, dsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, loud = 0, fr = 0, dots = 0, lit = 0, ndd = 0, whole = 0, irqs = 0, cmds = 0, mcus = 0, restores = 0, most = 0, frame_no = 0;
real free_at = 0.0; reg go = 0, vq = 0, cut = 0, iq = 0, cq = 0, mq = 0, rq = 0;
wire on = !emu.reset;
wire m_take = `M.cpu_cen && !`M.mreq_n && !`M.rd_n, s_take = `S.ce_3mhz && !`S.cpu_mreq_n && !`S.cpu_rd_n;
wire [63:0] cpu = {`M.cpu_address, `M.cpu_dout, m_take ? `M.main_z80.cpu_din : 8'd0, `M.mreq_n, `M.iorq_n, `M.rd_n, `M.wr_n, `M.m1_n, `M.busak_n,
	`M.irq_pending, `M.sound_command_pending, `M.rom_bank, `M.flip_screen, `M.pause_ack, `M.cpu_cen, 2'd0, `M.sound_command};
wire [63:0] snd = {`S.cpu_addr, `S.cpu_data_out, s_take ? `S.cpu_data_in : 8'd0, `S.cpu_mreq_n, `S.cpu_rd_n, `S.cpu_wr_n, `S.cpu_m1_n, `S.ym2203_irq_n,
	`S.sound_nmi_enabled, 2'd0, al, 8'd0};
wire [63:0] mcu = {`U.mcu_addr, `U.mcu_dout, `U.mcu_wr, `U.host_latch, `U.mcu_latch, `U.host_flag, `U.mcu_flag, `U.mcu_pa_out, `U.mcu_pb_out, 8'd0};
wire [63:0] score = {emu.hiscore.state, emu.hiscore.mem_address, emu.hiscore.mem_write, emu.hiscore.mem_write_data, emu.hiscore.current_sum, emu.hiscore.dirty,
	emu.hiscore.ready, emu.hiscore.nvram_pending, 16'd0};
wire [63:0] pic = {emu.game_r, emu.game_g, emu.game_b, emu.hsync_n_q, emu.vsync_n_q, emu.hblank_q, emu.vblank_q, emu.ce_pixel, emu.game_video_active,
	cep & de ? {r, g, b} : 24'd0, hs, vs, de, cep, sl, 4'd0};
wire [63:0] fb = {fben, fbb[31:8], fbw, fbh, fbs, 1'b0};
always @(posedge clk) begin
	if (on && !go) begin go <= 1; $display("SIG start"); end
	if (go) begin
		runclk <= runclk + 1;
		sig  <= ((sig ^ cpu) * 64'h100000001b3 + (sig >> 47)) ^ {mcu[62:0], mcu[63]} ^ {score[60:0], score[63:61]};
		vsig <= ((vsig ^ pic) * 64'h100000001b3 + (vsig >> 47)) ^ {fb[62:0], fb[63]};
		asig <= ((asig ^ snd) * 64'h100000001b3 + (asig >> 47)) ^ 64'(ax + 7 * ay);
		if (al != 0) loud <= loud + 1;
		if (runclk % 50000 == 0) $display("SIG %0d %h %h %h", runclk, sig, vsig, asig);
		iq <= `M.irq_pending; if (iq && !`M.irq_pending) irqs <= irqs + 1;
		cq <= `S.command_ack; if (`S.command_ack && !cq) cmds <= cmds + 1;
		mq <= `U.mcu_flag; if (`U.mcu_flag && !mq) mcus <= mcus + 1;
		rq <= emu.hiscore.mem_write; if (emu.hiscore.mem_write && !rq) restores <= restores + 1;
	end
	// the scaler's blanking: in the machine's own, when the write queue is empty on both boards
	vbl <= emu.v_count == 249 || emu.v_count < 4;
	if (emu.ce_pixel && emu.h_count == 0 && emu.v_count == 248 && go) begin
		frame_no <= frame_no + 1; $display("SIG DDR %0d %0d %h", frame_no, ndd, dsig);
	end
end
wire [31:0] WANT = FX == 0 ? 57344 : 114688;
always @(posedge vclk) if (go) begin
	vq <= vs; if (!on) cut <= 1;
	if (cep && de) begin dots <= dots + 1; if ({r, g, b} != 0) lit <= lit + 1; end
	if (vs && !vq) begin
		fr <= fr + 1; $display("PIC frame %0d: %0d dots, %0d lit, %0d DDR writes so far", fr, dots, lit, ndd);
		if (fr > (FX != 0 ? 2 : 1) && !cut && on) begin whole <= whole + 1; if (dots != WANT || lit < dots / 4) begin wrong <= wrong + 1; $display("FAIL frame"); end end
		dots <= 0; lit <= 0; cut <= 0;
	end
end
// the DDR port takes a word in TW ns, and nothing for 2 us of every 20. This board's BUSY answers a write in the same clock
// (sys/de25/ddr_ll.sv); upstream's queue cannot live with that, so the DE10 side sees it without a write too.
always @(posedge dclk) begin
	if (dwe && !dbusy) begin ndd <= ndd + 1; dsig <= (dsig ^ {dad, dbe, ddi[26:0]} ^ {dbc, 24'd0, ddi[63:32]}) * 64'h100000001b3 + (dsig >> 47);
		free_at = ((free_at > $realtime - 20.8) ? free_at : $realtime) + TW; end
	blocked <= ($realtime + 20.8 < free_at) || ($rtoi($realtime) % 20000) < 2000;
	if (emu.rotate_fifo_occupancy > most) most <= emu.rotate_fifo_occupancy;
end
`ifdef MISTER_DE25
assign dbusy = dwe & blocked;
`else
assign dbusy = blocked;
`endif

// ---- each pad button alone: the one input bit it changes ({player1, player2, starts, the 6805's coins})
typedef struct packed { bit j; bit [3:0] b; bit [25:0] v; } pad_t;
localparam pad_t PAD [16] = '{
	'{0, 0, 26'h0080000}, '{0, 1, 26'h0040000}, '{0, 2, 26'h0100000}, '{0, 3, 26'h0200000}, '{0, 4, 26'h0400000}, '{0, 5, 26'h0800000},
	'{0, 6, 26'h0000040}, '{0, 7, 26'h0000080}, '{0, 8, 26'h0000001}, '{0, 9, 26'h0000002},
	'{1, 0, 26'h0000800}, '{1, 1, 26'h0000400}, '{1, 2, 26'h0001000}, '{1, 3, 26'h0002000}, '{1, 4, 26'h0004000}, '{1, 5, 26'h0008000}};
wire [25:0] ports = {~emu.player1_inputs_n, ~emu.player2_inputs_n, ~emu.starts_service, 2'b00} ^ {24'd0, emu.coin_active};
wire [127:0] OPT = 128'(FX) << 15 | 128'(ORI) << 12 | 128'(SPEED) << 19 | (CRT != 0 ? 128'(CRT) << 55 | 128'd5 << 60 | 128'd30 << 67 | 128'd1 << 54 : 128'd0);
reg [7:0] nv [0:175];
initial begin int k, bad, fs; reg [15:0] pc;
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("fx=%d", FX)); void'($value$plusargs("ori=%d", ORI)); void'($value$plusargs("crt=%d", CRT));
	void'($value$plusargs("speed=%d", SPEED)); void'($value$plusargs("tw=%f", TW)); void'($value$plusargs("roms=%s", ROMS));
	repeat (400) @(posedge clk);
	uio(16'h1E, OPT | 128'd1, 8);
	load(0, "0.bin"); load(1, "1.bin"); load(2, "2.bin"); load(3, "3.bin"); load(4, "4.bin"); load(5, "5.bin"); load(6, "6.bin"); load(7, "7.bin");
	fw[0] = 16'h55; fw[1] = 16'd254; frame(2); fw[0] = 16'h53; fw[1] = 16'hFF; frame(2); fw[0] = 16'h54; fw[1] = 16'hC35A; frame(2); fw[0] = 16'h53; fw[1] = 0; frame(2);
	ck("the DIP switches", {emu.dip_a, emu.dip_b} == 16'h5AC3);
	uio(16'h1E, OPT, 8);
	while (fr < 1) @(posedge clk);
	bad = 0;
	for (int i = 0; i < 16; i++) begin
		if (!$test$plusargs("nopad")) uio(PAD[i].j ? 16'h03 : 16'h02, 128'd1 << PAD[i].b, 1);
		repeat (20000) @(posedge clk);
		if (ports !== PAD[i].v) begin bad++; $display("     pad %0d bit %0d: ports %h", PAD[i].j, PAD[i].b, ports); end
		uio(PAD[i].j ? 16'h03 : 16'h02, 128'd0, 1);
	end
	ck($sformatf("each pad button on its own port bit, %0d of 16 wrong", bad), bad == 0 && ports == 0);
	// Pause: the Z80 gives up its bus and stands; pressed again, it goes on
	uio(16'h02, 128'd1 << 11, 1); repeat (3000) @(posedge clk); uio(16'h02, 128'd0, 1); pc = `M.cpu_address; repeat (100000) @(posedge clk);
	ck("Pause stops the CPU", `M.pause_ack && pc == `M.cpu_address);
	uio(16'h02, 128'd1 << 11, 1); repeat (3000) @(posedge clk); uio(16'h02, 128'd0, 1);
	ck("and lets it go on", !`M.pause_ack);
	// the scores: found after 20 ms, one changed by Fire, read back as Main saves them
	k = 0; while (!emu.hiscore.ready && k < 6000000) begin @(posedge clk); k++; end
	ck("the scores are found", emu.hiscore.ready);
	uio(16'h02, 128'd1 << 4, 1); repeat (60000) @(posedge clk); uio(16'h02, 128'd0, 1);
	ck("a changed score asks to be saved", emu.hiscore.dirty);
	upload(16'd8, 88);
	for (int i = 0; i < 88; i++) $display("SIG UP %0d %h", i, got[i]);
	ck("the saved file holds the changed score", got[8][7:0] == 8'h77 && got[0] !== got[1]);
	ck("saved, nothing more to save", !emu.hiscore.dirty);
	// a score file from Main, then a reset: it goes back into the game's RAM
	load(8, "8.bin"); for (int i = 0; i < 176; i++) nv[i] = img[i];
	ck("the score file is taken", emu.hiscore.nvram_pending);
	uio(16'h1E, OPT | 128'd1, 8); repeat (20000) @(posedge clk); uio(16'h1E, OPT, 8);
	k = 0; while (restores == 0 && k < 6000000) begin @(posedge clk); k++; end
	repeat (3000) @(posedge clk);
	ck("and restored after a reset", restores == 1 && `WORK(16'h1F20) == nv[32] && `WORK(16'h1F9E) == nv[158]);
	upload(16'd8, 88); for (int i = 0; i < 88; i++) $display("SIG UP2 %0d %h", i, got[i]);
	fs = fr; while (fr < fs + FRAMES) @(posedge clk);
	ck($sformatf("the programs run: %0d IRQs, %0d sound commands, %0d bytes from the 6805", irqs, cmds, mcus), irqs > 3 && cmds > 3 && mcus > 20);
	ck($sformatf("sound on %0d of %0d clocks", loud, runclk), loud > runclk / 4);
	ck($sformatf("%0d whole frames, picture counted", whole), whole > 1);
	ck($sformatf("%0d DDR writes, at most %0d waiting, none lost", ndd, most), !led && (ndd > 100000) == (ORI < 2) && fben === (ORI < 2));
`ifdef MISTER_DE25
	ck("the SDRAM pins are at rest", {emu.SDRAM_CKE, emu.SDRAM_CLK, emu.SDRAM_nCS} === 3'b001);
`endif
	$display("%s daikaiju_emu, %0d clocks run", wrong == 0 ? "PASS" : "FAIL", runclk); $finish; forever @(posedge clk);
end
endmodule
