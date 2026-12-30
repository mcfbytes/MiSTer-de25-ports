// SPDX-License-Identifier: GPL-3.0-or-later
// The whole emu with the real hps_io, started as Main starts it: the reset option on, the ROM set over the OCRAM download
// player, the DIP switches, the options, the reset off, then pads while the made-up program (appoooh_prog.py) runs.
// Built twice, with MISTER_DE25 and as the DE10 text: from the start of the board on, a signature of every clock.
`timescale 1ns/1ps
`ifdef MISTER_DE25
`define WORK emu.board.memory.work_ram.mem
`else
`define WORK emu.board.memory.work_ram
`endif
module appoooh_emu_tb;
reg clk = 0; always #10 clk = ~clk;                          // CLK_50M, the only clock
reg rst = 1; initial begin #4000 rst = 0; end
int FRAMES = 4, INDEX = 0, FX = 0, SHORT = 0; bit ROT = 0; real TW = 37.0; string ROM = "rom.bin";

wire [383:0] bus;
wire vclk, hs, vs, de, cep, fben, dclk, dwe, drd; wire [7:0] r, g, b, dbe, dbc; wire [1:0] sl; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi;
wire [12:0] ax, ay; reg dbusy = 0;
emu emu(.CLK_50M(clk), .RESET(rst), .HPS_BUS(bus), .CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
	.VGA_DE(de), .VGA_SL(sl), .VIDEO_ARX(ax), .VIDEO_ARY(ay), .AUDIO_L(al), .AUDIO_R(ar), .CLK_AUDIO(1'b0), .OSD_STATUS(1'b0),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(dbc), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(64'd0),
	.DDRAM_DOUT_READY(1'b0), .DDRAM_WE(dwe), .DDRAM_RD(drd));

// ---- the link: the download player's frames, and option and pad words straight on the bus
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
task automatic uio(input [15:0] op, input [127:0] v, input int n);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i <= n; i++) begin io_d <= (i == 0) ? op : v[(i-1)*16 +: 16]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask

// ---- the running machine, signed on every clock from its start on
longint unsigned sig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325;
int unsigned n = 0, runclk = 0, loud = 0, fr = 0, fc = 0, dots = 0, lit = 0, ndd = 0, whole = 0, bytes = 0, mdots = 0;
int unsigned ddr_n = 0; real free_at = 0.0; reg go = 0, vs_q = 0; wire on = emu.running;
wire [63:0] cpu = {emu.board.addr, emu.board.dout, emu.board.di, emu.board.mreq_n, emu.board.iorq_n, emu.board.rd_n, emu.board.wr_n,
	emu.board.m1_n, emu.board.nmi_n, emu.board.p1, emu.board.p2, emu.board.frame_event, 4'd0};
wire [28:0] pic = {emu.r, emu.g, emu.b, emu.hs, emu.vs, emu.hb, emu.vb, emu.ce};
wire [31:0] scl = {cep & de ? {r, g, b} : 24'd0, hs, vs, de, cep, sl, 2'd0};      // the scaler's input: colour where a dot is shown
always @(posedge clk) begin
	n <= n + 1;
	if (on && !go) begin go <= 1; $display("SIG start %0d", n); end
	if (go) begin
		runclk <= runclk + 1;
		sig  <= (sig ^ cpu) * 64'h100000001b3 + (sig >> 47);
		vsig <= (vsig ^ {pic, 3'd0, scl}) * 64'h100000001b3 + (vsig >> 47);
		asig <= (asig ^ {emu.board.sa, 2'd0, ax[3:0], ay[3:0], emu.board.sd, al, ar}) * 64'h100000001b3 + (asig >> 47);
		if (al != 0) loud <= loud + 1;
		if (runclk % 50000 == 0) $display("SIG %0d %h %h %h", runclk, sig, vsig, asig);
		vs_q <= emu.vs; if (emu.vs && !vs_q) fc <= fc + 1;
	end
end
reg vq = 0, cut = 0; wire signed [31:0] WANT = FX == 0 ? 57344 : FX == 1 ? 229376 : 114688;   // the doubler adds a dot on some lines, on the DE10 too
always @(posedge vclk) if (go) begin
	vq <= vs; if (!on) cut <= 1;
	if (cep && de) begin dots <= dots + 1; if ({r, g, b} != 0) lit <= lit + 1; end
	if (vs && !vq) begin
		fr <= fr + 1; $display("PIC frame %0d: %0d dots, %0d lit, %0d DDR writes", fr, dots, lit, ndd);
		if (fr > 1 && !cut && on) begin whole <= whole + 1; if ($signed(dots) - WANT > (FX != 0 ? 200 : 0) || WANT - $signed(dots) > 0 || lit < dots / 4) wrong <= wrong + 1; end
`ifdef MISTER_DE25
		if (fr > 2 && !cut && on && ndd != (ROT ? dots : 0) && SHORT == 0) wrong <= wrong + 1;
`endif
		dots <= 0; lit <= 0; ndd <= 0; cut <= 0;
	end
end
// the DDR port takes a word in TW ns, and nothing for 2 us of every 20
always @(posedge dclk) begin
	if (dwe && !dbusy) begin if (!(vs && !vq)) ndd <= ndd + 1; free_at = ((free_at > $realtime - 20.0) ? free_at : $realtime) + TW; end
	dbusy <= ($realtime + 20.0 < free_at) || ($rtoi($realtime) % 20000) < 2000;
end

// ---- each pad button alone: what it does to the three input ports
typedef struct packed { bit j; bit [3:0] b; bit [23:0] v; } pad_t;
localparam pad_t PAD [19] = '{
	'{0, 0, 'h020000}, '{0, 1, 'h080000}, '{0, 2, 'h040000}, '{0, 3, 'h010000}, '{0, 4, 'h100000}, '{0, 5, 'h800000}, '{0, 6, 'h000001},
	'{0, 7, 'h002000}, '{0, 8, 'h004000}, '{0, 9, 'h200000}, '{0, 10, 'h000004}, '{0, 11, 'h400000},
	'{1, 0, 'h000200}, '{1, 1, 'h000800}, '{1, 2, 'h000400}, '{1, 3, 'h000100}, '{1, 4, 'h001000}, '{1, 5, 'h008000}, '{1, 6, 'h000002}};
wire [23:0] ports = {emu.board.p1, emu.board.p2, emu.board.button3};
initial begin int fd, size, k, bad, fs;
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("index=%d", INDEX)); void'($value$plusargs("fx=%d", FX));
	void'($value$plusargs("rot=%d", ROT)); void'($value$plusargs("tw=%f", TW)); void'($value$plusargs("rom=%s", ROM)); void'($value$plusargs("short=%d", SHORT));
	fd = $fopen(ROM, "rb"); size = $fread(img, fd); $fclose(fd);
	repeat (400) @(posedge clk);
	uio(16'h1E, 128'd1, 8);
	load(16'(INDEX), size - SHORT);
	if (SHORT != 0) begin
		uio(16'h1E, 128'd0, 8); repeat (20000) @(posedge clk);
		if (emu.load_error && !emu.running) $display("PASS a short file does not start the board"); else $display("FAIL a short file starts the board");
		$finish; forever @(posedge clk);
	end
	img[0] = 8'h5A; img[1] = 8'hC3; load(16'd254, 2);
	uio(16'h1E, 128'(FX) << 3 | 128'(ROT) << 2 | 128'd1, 8);
	ck("the ROM set is whole, the board waits", emu.loaded && !emu.load_error && !emu.running);
	ck("the DIP switches", {emu.dip1, emu.dip2} == 16'h5AC3);
	uio(16'h1E, 128'(FX) << 3 | 128'(ROT) << 2, 8);
	k = 0; while (!emu.running && k < 20000) begin @(posedge clk); k++; end
	ck("the board starts", emu.running);
	while (fr < 2) @(posedge clk);
	bad = 0;
	for (int i = 0; i < 19; i++) begin
		if (!$test$plusargs("nopad")) uio(PAD[i].j ? 16'h03 : 16'h02, 128'd1 << PAD[i].b, 1);
		repeat (3000) @(posedge clk);
		if (ports !== PAD[i].v) begin bad++; $display("     pad %0d bit %0d: ports %h", PAD[i].j, PAD[i].b, ports); end
		uio(PAD[i].j ? 16'h03 : 16'h02, 128'd0, 1);
	end
	ck($sformatf("each pad button on its own port bit, %0d of 19 wrong", bad), bad == 0 && ports == 0);
	while (fr < 4) @(posedge clk);
	k = int'(emu.board.nmi_enable);
	uio(16'h1E, 128'(FX) << 3 | 128'(ROT) << 2 | 128'd1, 8); repeat (20000) @(posedge clk); ck("the menu's reset stops the board", !emu.running && k == 1);
	uio(16'h1E, 128'(FX) << 3 | 128'(ROT) << 2, 8);
	fs = fr; while (fr < fs + FRAMES) @(posedge clk);
	ck("the program runs and its interrupt counts", emu.running && emu.board.nmi_enable && `WORK[263] * 256 + `WORK[262] >= FRAMES - 3);
	ck("no line of the picture was late", !emu.board.deadline_error);
	ck($sformatf("sound on %0d of %0d clocks", loud, runclk), loud > runclk / 4);
	ck($sformatf("%0d whole frames, picture and DDR writes counted", whole), whole > 1);
`ifdef MISTER_DE25
	ck("no dot of the turned picture lost", !emu.rotation.wq_lost && fben === ROT);
	ck("the SDRAM pins are at rest", {emu.SDRAM_CKE, emu.SDRAM_CLK, emu.SDRAM_nCS} === 3'b001);
`endif
	$display("%s appoooh_emu, %0d clocks run", wrong == 0 ? "PASS" : "FAIL", runclk); $finish; forever @(posedge clk);
end
endmodule
