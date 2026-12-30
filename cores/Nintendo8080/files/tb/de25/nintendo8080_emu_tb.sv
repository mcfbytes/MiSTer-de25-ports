// SPDX-License-Identifier: GPL-3.0-or-later
// The whole emu with the real hps_io, started as Main starts the released Sheriff.mra: index 5, 0, 3, then the saved scores (4),
// all over the OCRAM download player; the options; the reset off; pads, a pause, the scores fetched, a reset from the menu.
// Built twice, with MISTER_DE25 and as the DE10 text: a signature of every clock from the start of the board on.
`timescale 1ns/1ps
`ifdef MISTER_DE25
`define WORK ram.mem
`else
`define WORK ram
`endif
module pll(input refclk, input rst, output outclk_0, output locked);   // the bench drives CLK_50M at the core's own 50.4 MHz
reg [5:0] n = 0; always @(posedge refclk) if (!locked) n <= n + 1'd1;
assign outclk_0 = refclk, locked = &n;
endmodule
module nintendo8080_emu_tb;
reg clk = 0; always #9.921 clk = ~clk;
reg rst = 1; initial begin #4000 rst = 0; end
int FRAMES = 2; bit [127:0] ST = 0; real TW = 37.0; string ROM = "rom.bin";
wire [2:0] FX = ST[15:13]; wire ROT = !ST[12];

wire [383:0] bus;
wire vclk, hs, vs, de, cep, fben, dclk, dwe, drd; wire [7:0] r, g, b, dbe, dbc; wire [1:0] sl; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi;
wire [12:0] ax, ay; reg dbusy = 0, osd = 0;
emu emu(.CLK_50M(clk), .RESET(rst), .HPS_BUS(bus), .CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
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
reg [7:0] img [0:(1<<16)-1];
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
task automatic fio(input [15:0] op, input [15:0] v); @(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); word(op); word(v); fp_en <= 0; repeat (6) @(posedge clk); endtask

// ---- the running machine, signed on every clock from its start on
longint unsigned sig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, dsig = 64'hcbf29ce484222325;
int unsigned n = 0, runclk = 0, loud = 0, snloud = 0, dac = 0, fr = 0, dots = 0, lit = 0, ndd = 0, whole = 0, nw = 0, irqs = 0, fbclk = 0, vwr = 0;
real free_at = 0.0; reg go = 0, irq_q = 0, dac_q = 0, ddr_end = 0; wire on = !emu.reset;
wire [127:0] cpu = {emu.board.cpu_address, emu.board.cpu_dout, emu.board.cpu_din, emu.board.cpu_status, emu.board.cpu_sync, emu.board.cpu_dbin,
	emu.board.cpu_wr_n, emu.board.cpu_inte, emu.board.irq, emu.board.irq_vector, emu.input0, emu.input1, emu.input2, emu.board.shift_data,
	emu.board.flip, emu.game_paused, emu.reset, emu.hs_pause, emu.hs_write, emu.hs_upload_req, 3'd0} ^ {emu.hs_address, emu.hs_to_ram, 104'd0} ^ {emu.hs_to_hps, 72'd0};
wire [79:0] pic = {emu.board_rgb, emu.board_hblank, emu.board_vblank, emu.board_hsync, emu.board_vsync, emu.board_ce, cep & de ? {r, g, b} : 24'd0,
	hs, vs, de, cep, sl, ax, ay, 16'd0};
wire [95:0] snd = {al, ar, emu.board.sound_pc, emu.board.sound_p1, emu.board.sound_p2, emu.board.sound1, emu.board.sound2, emu.board.sn_sample, 4'd0};
always @(posedge clk) begin
	n <= n + 1;
	if (on && !go) begin go <= 1; $display("SIG start %0d", n); end
	if (go) begin
		runclk <= runclk + 1;
		sig  <= (sig ^ cpu[63:0] ^ {cpu[64 +: 32], cpu[96 +: 32]}) * 64'h100000001b3 + (sig >> 47);
		vsig <= (vsig ^ pic[63:0] ^ {pic[79:64], 48'd0}) * 64'h100000001b3 + (vsig >> 47);
		asig <= (asig ^ snd[63:0] ^ {snd[95:64], 32'd0}) * 64'h100000001b3 + (asig >> 47);
		if (al != 0) loud <= loud + 1; if (emu.board.sn_sample != 0) snloud <= snloud + 1;
		dac_q <= emu.board.sound_dac; if (dac_q != emu.board.sound_dac) dac <= dac + 1;
		irq_q <= emu.board.irq; if (emu.board.irq && !irq_q) irqs <= irqs + 1;
		if (emu.board.cpu_write && !emu.board.cpu_status[4] && emu.board.cpu_address[14:13] == 2'b10) vwr <= vwr + 1;
		if (runclk % 50000 == 0) $display("SIG %0d %h %h %h", runclk, sig, vsig, asig);
	end
end
longint unsigned psig = 64'hcbf29ce484222325; int unsigned nd = 0, bfr = 0; reg bvq = 0;      // DOT: the dots from the board's third frame on
reg vq = 0, cut = 0; wire signed [31:0] WANT = FX == 0 ? 57344 : FX == 1 ? 229376 : 114688;
always @(posedge vclk) if (go) begin
	vq <= vs; if (!on) cut <= 1;
	bvq <= emu.board_vsync; if (emu.board_vsync && !bvq) bfr <= bfr + 1;
	if (cep && de && bfr > 2) begin nd <= nd + 1; psig <= (psig ^ {r, g, b}) * 64'h100000001b3 + (psig >> 47); if (nd % 20000 == 19999) $display("DOT %0d %h", nd, psig); end
	if (cep && de) begin dots <= dots + 1; if ({r, g, b} != 0) lit <= lit + 1; end
	if (vs && !vq) begin
		fr <= fr + 1; $display("PIC frame %0d: %0d dots, %0d lit, %0d DDR writes", fr, dots, lit, ndd);
		if (fr > 1 && !cut && on) begin whole <= whole + 1; if ($signed(dots) != WANT || lit < 1000) wrong <= wrong + 1;
			if (fr > 4 && ndd != (ROT ? dots : 0)) begin wrong <= wrong + 1; $display("     DDR writes lost"); end end
		dots <= 0; lit <= 0; ndd <= 0; cut <= 0;
	end
end
// the DDR port takes a word in TW ns, and nothing for 2 us of every 20; a held word must not change
reg was = 0; reg [100:0] held; int unsigned moved = 0;
always @(posedge dclk) begin
	if (dwe && !dbusy) begin
		if (!(vs && !vq)) ndd <= ndd + 1; free_at = ((free_at > $realtime - 19.8) ? free_at : $realtime) + TW;
		if (!ddr_end) begin nw <= nw + 1; dsig <= (dsig ^ ddi ^ {dad, 27'd0, dbe}) * 64'h100000001b3 + (dsig >> 47); if (nw % 20000 == 0) $display("DDR %0d %h", nw, dsig); end
	end
	if (was && on && {dwe, dad, ddi, dbe[7:1]} !== held) moved <= moved + 1;
	was <= dwe & dbusy; held <= {dwe, dad, ddi, dbe[7:1]};
	dbusy <= ($realtime + 19.8 < free_at) || ($rtoi($realtime) % 20000) < 2000;
end

// ---- each pad button alone: what it does to the three input ports (IN0, IN1, IN2)
localparam bit [23:0] PAD0 [12] = '{'h010000, 'h020000, 'h080000, 'h040000, 'h000001, 'h000004, 'h000008, 'h000080, 'h100000, 'h200000, 'h400000, 'h800000};
localparam bit [23:0] PAD1 [12] = '{'h000100, 'h000200, 'h000800, 'h000400, 'h000002, 'h000004, 'h000008, 'h000080, 'h001000, 'h002000, 'h004000, 'h008000};
wire [23:0] ports = {emu.input0, emu.input1, emu.input2}; reg [7:0] up [0:2];
initial begin int fd, size, k, bad, fs; int unsigned a; bit held_ok;
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("st=%h", ST)); void'($value$plusargs("tw=%f", TW)); void'($value$plusargs("rom=%s", ROM));
	repeat (400) @(posedge clk);
	uio(16'h1E, 128'd1, 8);
	img[0] = 8'h00; load(16'd5, 1);
	fd = $fopen(ROM, "rb"); size = $fread(img, fd); $fclose(fd);
	ck("the ROM set has the released MRA's length, 4800 hex", size == 'h4800); load(16'd0, size);
	{img[0], img[1], img[2], img[3], img[4], img[5], img[6], img[7], img[8], img[9], img[10], img[11], img[12], img[13], img[14], img[15],
	 img[16], img[17], img[18], img[19], img[20], img[21], img[22], img[23]} = 192'h0003000000FF00020002000100FF0400_000060F103000000;   // the MRA's, with a shorter first wait
	load(16'd3, 24); img[0] = 8'h11; img[1] = 8'h22; img[2] = 8'h33; load(16'd4, 3);
	uio(16'h1E, ST | 128'd1, 8); repeat (1000) @(posedge clk);
	ck("loaded, and the board waits", emu.rom_loaded && emu.hs_configured && !on);
	uio(16'h1E, ST, 8);
	k = 0; while (!on && k < 20000) begin @(posedge clk); k++; end
	ck("the board starts", on);
	ck("the DIP switches of the menu", emu.input3 == {!ST[10], ~ST[40:36], ST[9:8]});
	while (irqs < 4) @(posedge clk);
	`define SCORE {emu.board.`WORK[14'h20F1], emu.board.`WORK[14'h20F2], emu.board.`WORK[14'h20F3]}
	ck($sformatf("the saved scores are in the game's RAM: %h", `SCORE), `SCORE == 24'h112233);
	bad = 0;
	for (int i = 0; i < 24; i++) begin
		if (!$test$plusargs("nopad")) uio(i > 11 ? 16'h03 : 16'h02, 128'd1 << (i % 12), 1);
		repeat (3000) @(posedge clk);
		if (ports !== (i > 11 ? PAD1[i-12] : PAD0[i])) begin bad++; $display("     pad %0d bit %0d: ports %h", i / 12, i % 12, ports); end
		uio(i > 11 ? 16'h03 : 16'h02, 128'd0, 1);
	end
	ck($sformatf("each pad button on its own port bit, %0d of 24 wrong", bad), bad == 0 && ports == 0);
	uio(16'h02, 128'h1000, 1); repeat (300) @(posedge clk); a = 32'(emu.board.cpu_address); held_ok = emu.game_paused; uio(16'h02, 128'h0, 1);
	repeat (20000) begin @(posedge clk); if (32'(emu.board.cpu_address) != a) held_ok = 0; end
	uio(16'h02, 128'h1000, 1); uio(16'h02, 128'h0, 1); repeat (300) @(posedge clk);
	ck("the pause button stops the CPU and lets it go", held_ok && !emu.game_paused);
	while (irqs < 8) @(posedge clk);
	osd <= 1; k = 0; while (!emu.hs_upload_req && k < 200000) begin @(posedge clk); k++; end
	ck("a new score asks to be saved", k < 200000); repeat (200) @(posedge clk);
	fio(16'h55, 16'd4); fio(16'h53, 16'h00AA);
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); word(16'h54); for (int i = 0; i < 3; i++) begin word(0); up[i] = bus[7:0]; end
	fp_en <= 0; repeat (6) @(posedge clk); fio(16'h53, 16'h0000); osd <= 0;
	ck($sformatf("the scores as Main reads them: %h %h %h", up[0], up[1], up[2]), {up[0], up[1], up[2]} == 24'h110633);
	fs = fr; while (fr < fs + FRAMES) @(posedge clk);
	ddr_end = 1;
	uio(16'h1E, ST | 128'd1, 8); repeat (20000) @(posedge clk); ck("the menu's reset stops the board", !on);
	uio(16'h1E, ST, 8); a = vwr; repeat (300000) @(posedge clk); ck("and it starts again", on && vwr > a + 1000);
	ck($sformatf("%0d interrupts, %0d writes to the picture's RAM", irqs, vwr), irqs > 8 && vwr > 3000);
	ck($sformatf("sound: on for %0d of %0d clocks, the SN76477 for %0d, %0d DAC edges", loud, runclk, snloud, dac), loud > runclk / 10 && snloud > runclk / 50 && dac > 100);
	ck($sformatf("%0d whole frames, picture and DDR writes counted", whole), whole > 2);
	ck($sformatf("a DDR write is held while the port is busy, %0d changed", moved), moved == 0);
	ck("the picture is turned as the menu says", fben === (ROT || 1'b0));
`ifdef MISTER_DE25
	ck("no dot of the turned picture lost", !emu.rotation.mapper.wq_lost);
	ck("the SDRAM pins are at rest", {emu.SDRAM_CKE, emu.SDRAM_CLK, emu.SDRAM_nCS} === 3'b001);
`endif
	$display("%s nintendo8080_emu, %0d clocks run", wrong == 0 ? "PASS" : "FAIL", runclk); $finish; forever @(posedge clk);
end
endmodule
