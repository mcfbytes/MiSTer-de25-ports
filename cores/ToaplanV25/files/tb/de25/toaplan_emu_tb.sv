// SPDX-License-Identifier: GPL-3.0-or-later
// The whole emu with the real hps_io, driven over HPS_BUS as Main drives it: board number (index 1), score layout (5), ROM image (0),
// DIP switches (254), options, pads, a save state and its restore, the score upload. Two strict SDRAM chips on the pins, DDR behind a
// port that is busy as this board's. Built with MISTER_DE25 and as the DE10 text; made-up programs (toaplan_prog.py).
`timescale 1ps/1ps
module toaplan_emu_tb;
int FRAMES = 5, BOARD = 0, PH = 9336, TW = 16500, TR = 407000, SAVE = 1, SHUT = 2000000; bit [127:0] ST = 0; string ROM = "rom.bin", SND = "";
parameter integer STRICT = 1;
localparam real H = 6172.84;
reg clk0 = 0, pad = 0;
initial begin void'($value$plusargs("ph=%d", PH)); forever begin #(H) clk0 = 1; #(H) clk0 = 0; end end
initial begin #2; #(PH - 2); forever begin #(H) pad = 1; #(H) pad = 0; end end
reg rst = 1; initial begin #4000000 rst = 0; end

wire [383:0] bus;
wire vclk, hs, vs, de, cep, fben, fblk, dclk, dwe, drd; wire [7:0] r, g, b, dbe, dbc; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi; wire [31:0] fbb;
wire [12:0] ax, ay; reg osd = 0; reg [63:0] ddo = 0; reg ddv = 0; wire dbusy;
wire [12:0] A; wire [1:0] BA; wire ncs, nras, ncas, nwe, ml, mh, sck; wire [15:0] dq;
emu emu(.CLK_50M(clk0), .RESET(rst), .HPS_BUS(bus), .CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs),
	.VGA_DE(de), .VIDEO_ARX(ax), .VIDEO_ARY(ay), .AUDIO_L(al), .AUDIO_R(ar), .CLK_AUDIO(1'b0), .OSD_STATUS(osd),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.FB_EN(fben), .FB_BASE(fbb), .FB_FORCE_BLANK(fblk), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(dbc), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(ddo),
	.DDRAM_DOUT_READY(ddv), .DDRAM_WE(dwe), .DDRAM_RD(drd),
	.SDRAM_CLK(sck), .SDRAM_CKE(), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(dq), .SDRAM_DQML(ml), .SDRAM_DQMH(mh), .SDRAM_nCS(ncs),
	.SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_nWE(nwe));
wire clk = vclk;
`ifdef TP_V25
`define RAMC emu.storage.ram
`define CPU emu.board.cpu
`define RST emu.board_reset
`else
`define RAMC emu.sdram.ram
`define CPU emu.board.bus
`define RST emu.rst_board
`endif

// ---- the SDRAM's chips; clock out and data in take 1.6 ns
reg [20:0] pins = 21'h0E0000; reg [15:0] dqc = 0; reg drv = 0;
always @(ncs, nras, ncas, nwe, BA, A, mh, ml) pins = {ncs, nras, ncas, nwe, BA, A, mh, ml};
always @(`RAMC.dq_out) dqc = `RAMC.dq_out;
always @(`RAMC.dq_oe) drv = `RAMC.dq_oe;
wire [15:0] q0, q1; wire oe0, oe1; reg [15:0] q0d = 0, q1d = 0; reg oe0d = 0, oe1d = 0;
always @(q0) q0d <= #1600 q0;  always @(q1) q1d <= #1600 q1;
always @(oe0) oe0d <= #1600 oe0;  always @(oe1) oe1d <= #1600 oe1;
assign dq = oe0d ? q0d : oe1d ? q1d : 16'hzzzz;
toaplan_sdram_model #(.STRICT(STRICT), .CHIP(0)) c0(.clk(sck), .cs_n(pins[20]), .ras_n(pins[19]), .cas_n(pins[18]), .we_n(pins[17]), .ba(pins[16:15]), .a(pins[14:2]),
	.dqm(pins[1:0]), .dq_i(dqc), .dq_i_oe(drv), .dq_o(q0), .dq_o_oe(oe0));
toaplan_sdram_model #(.STRICT(STRICT), .CHIP(1)) c1(.clk(sck), .cs_n(~pins[20]), .ras_n(pins[19]), .cas_n(pins[18]), .we_n(pins[17]), .ba(pins[16:15]), .a(pins[14:2]),
	.dqm(pins[1:0]), .dq_i(dqc), .dq_i_oe(drv), .dq_o(q1), .dq_o_oe(oe1));

// ---- DDR: a command every TW ps, a read's word after TR ps, nothing for SHUT ps (2 us) of every 20 us, for the scaler. On this board BUSY answers
// a command in the same clock (sys/de25, ddr_ll); the DE10's port says it a clock before
logic [63:0] ddr [int unsigned];
longint free_at = 0; reg shut = 0, was = 0; reg [101:0] held = 0; int unsigned moved = 0, nrot = 0, nslot = 0, nread = 0, qmax = 0, stall = 0, stall_m = 0;
always @(posedge dclk) shut <= (longint'($time) + 12346 < free_at) || (longint'($time) % 20000000) < longint'(SHUT);
`ifdef MISTER_DE25
assign dbusy = (dwe | drd) & shut;
`else
assign dbusy = shut;
`endif
wire slot_op = dad >= 29'h07000000;
longint unsigned rsig = 64'hcbf29ce484222325, ssig = 64'hcbf29ce484222325;
reg [63:0] rq [$]; longint rt [$];
always @(posedge dclk) begin : port_
	logic [63:0] w;
	ddv <= 0;
	if ((dwe | drd) && !dbusy) begin
		free_at = ((free_at > longint'($time)) ? free_at : longint'($time)) + longint'(TW);
		w = ddr.exists(int'(dad)) ? ddr[int'(dad)] : 64'd0;
		if (dwe) begin
			for (int i = 0; i < 8; i++) if (dbe[i]) w[8*i +: 8] = ddi[8*i +: 8];
			if (slot_op) begin nslot++; ddr[int'(dad)] = w; end
			else begin nrot++; if (go && !stop) rsig = (rsig ^ ddi ^ {dad, 27'd0, dbe}) * 64'h100000001b3 + (rsig >> 47); end
		end else begin nread++; rq.push_back(w); rt.push_back(longint'($time) + longint'(TR)); end
	end
	if (rt.size() != 0 && longint'($time) >= rt[0]) begin ddo <= rq.pop_front(); void'(rt.pop_front()); ddv <= 1; end
	if (was && {dwe, drd, dad, ddi, dbe[7:1]} !== held) moved++;
	was <= (dwe | drd) & dbusy; held <= {dwe, drd, dad, ddi, dbe[7:1]};
	stall = ((dwe | drd) & dbusy) ? stall + 1 : 0; if (stall > stall_m) stall_m = stall;
end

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
task automatic ck(input string what, input bit ok); $display("%s %s (at %0d us)", ok ? "ok  " : "FAIL", what, $time / 1000000); $fflush; if (!ok) wrong++; endtask
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 100000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] fw [0:257];
task automatic frame(input int n);
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (int j = 0; j < n; j += 2) entry(0, {(j + 1 < n) ? fw[j+1] : 16'd0, fw[j]});
endtask
reg [7:0] img [0:1048575];
task automatic load(input [15:0] ix, input int size); int n;
	fw[0] = 16'h55; fw[1] = ix; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h00FF; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {8'd0, img[p+i]};
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (100) @(posedge clk);
endtask
task automatic word(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); endtask
task automatic uio(input [15:0] op, input [127:0] v, input int n);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	word(op); for (int i = 0; i < n; i++) word(v[i*16 +: 16]);
	io_en <= 0; repeat (6) @(posedge clk);
endtask
task automatic fio(input [15:0] op, input [15:0] v);
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); word(op); word(v); fp_en <= 0; repeat (6) @(posedge clk);
endtask

// ---- the running machine, signed on every clock from the board's start on; the order of its bus cycles and samples apart
longint unsigned sig = 64'hcbf29ce484222325, bsig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, psig = 64'hcbf29ce484222325;
int unsigned runclk = 0, loud = 0, fr = 0, dots = 0, lit = 0, nb = 0, na = 0, irq = 0, lrot = 0, tdots = 0, d0 = 0, r0 = 0; reg rset = 0;
always @(posedge vs) $fflush;
reg go = 0, stop = 0, armed = 0, asq = 1, iq = 0, vq = 0; reg [15:0] aq = 0, busd = 0; int TB = 0, TN = 0;     // +tb, +tn: print TN bus cycles from number TB on
initial begin void'($value$plusargs("shut=%d", SHUT)); void'($value$plusargs("tb=%d", TB)); void'($value$plusargs("tn=%d", TN)); end
`define N(s) `CPU.s
wire [63:0] cpu = {`N(as_n), `N(rw_n), `N(uds_n), `N(lds_n), `N(cpu_addr), `N(cpu_dout), `N(cpu_dtack_n), 20'd0};
wire i_now = &`N(cpu_ipl_n);
always @(posedge clk) begin
	if (!`RST && !go && armed) begin go <= 1; $display("SIG start"); end
	if (go && !stop) begin
		runclk <= runclk + 1;
		sig <= (sig ^ cpu ^ {al, ar, 2'd0, hs, vs, de, cep, ax[3:0], (cep & de) ? {r, g, b} : 24'd0}) * 64'h100000001b3 + (sig >> 47);
		if (runclk % 100000 == 0) $display("SIG %0d %h", runclk, sig);
		asq <= `N(as_n); iq <= i_now;
		if (asq && !`N(as_n)) begin nb <= nb + 1; end
		if (!asq && `N(as_n) && nb >= TB && nb < TB + TN) $display("T %0d %0d %s %h %h", nb, runclk, `N(rw_n) ? "r" : "w", {`N(cpu_addr), 1'b0}, busd);
		if (!`N(as_n)) busd <= `N(rw_n) ? `N(cpu_bus_in) : `N(cpu_dout);
		if (!asq && `N(as_n)) bsig <= (bsig ^ {`N(rw_n), `N(cpu_addr), 40'd0}) * 64'h100000001b3 + (bsig >> 47);
		if (iq && !i_now) begin irq <= irq + 1; $display("BUS irq %0d at %0d: %0d cycles, order %h, samples %0d %h", irq, runclk, nb, bsig, na, asig); end
		aq <= al; if (al != aq) begin na <= na + 1; asig <= (asig ^ {48'd0, al}) * 64'h100000001b3 + (asig >> 47); end
		if (al != 0) loud <= loud + 1;
		vq <= vs;
		if (cep && de) tdots <= tdots + 1;
		if (cep && de) begin dots <= dots + 1; psig <= (psig ^ {40'd0, r, g, b}) * 64'h100000001b3 + (psig >> 47); if ({r, g, b} != 0) lit <= lit + 1; end
		if (vs && !vq) begin
			fr <= fr + 1; $display("PIC frame %0d: %0d dots, %0d lit, %h", fr, dots, lit, psig);
			$display("ROT frame %0d: %0d writes, order %h", fr, nrot - lrot, rsig); lrot = nrot;
			if (fben && nrot != 0 && !rset) begin rset <= 1; d0 <= tdots; r0 <= nrot; end
			if (fr > 1 && fben && nrot == 0) begin wrong <= wrong + 1; $display("     no turned picture"); end
			dots <= 0; lit <= 0;
		end
	end
end
`ifdef TP_V25
wire [15:0] wram_frame = 16'(`CPU.cpu_addr);
`endif
task automatic frames(input int n); int f; f = fr; while (fr < f + n) @(posedge clk); endtask
function automatic longint unsigned slot_hash(input int unsigned at, output int n); longint unsigned h; h = 64'hcbf29ce484222325; n = 0;
	foreach (ddr[a]) if (a >= at && a < at + 32'h20000) begin n++; h = (h ^ ddr[a] ^ 64'(a)) * 64'h100000001b3 + (h >> 47); end
	return h;
endfunction
reg [7:0] up [0:255]; bit seen_info = 0; int info_at = 0;
wire inf = |bus[353 +: 21];
task automatic upload(input int size);
	fio(16'h55, 16'd2); fio(16'h53, 16'h00AA);
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); word(16'h54);
	for (int i = 0; i < size; i++) begin word(16'd0); repeat (8) @(posedge clk); up[i] = bus[7:0]; end
	fp_en <= 0; repeat (6) @(posedge clk);
	fio(16'h53, 16'h0000);
endtask
initial begin int size, k, fd, n, n2; longint unsigned h, h2; bit [127:0] s; int f0;
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("st=%h", ST)); void'($value$plusargs("tw=%d", TW)); void'($value$plusargs("tr=%d", TR));
	void'($value$plusargs("board=%d", BOARD)); void'($value$plusargs("rom=%s", ROM)); void'($value$plusargs("snd=%s", SND)); void'($value$plusargs("save=%d", SAVE));
	#5000000; repeat (400) @(posedge clk);
	uio(16'h1E, ST | 128'd1, 8);
	img[0] = 8'(BOARD); img[1] = 0;
`ifdef TP_V25
	load(16'd1, 1);
`else
	load(16'd1, 2);
`endif
	// the score layout: one range of 8 bytes at 0x40 of the work RAM, 5A..A5, which the program writes
	img[0] = 1; img[1] = 1; img[2] = 8'(BOARD); img[3] = 0; img[4] = 8'hDE; img[5] = 8'h25; img[6] = 8'h00; img[7] = 8'h01;
	img[8] = 0; img[9] = 8'h40; img[10] = 0; img[11] = 8; img[12] = 8'h5A; img[13] = 8'hA5;
	load(16'd5, 14);
	fd = $fopen(ROM, "rb"); size = $fread(img, fd); $fclose(fd); ck("the ROM image has its length", size == 'h20000);
	h = 0; for (int i = 0; i < size / 2; i++) h = (h ^ 64'({img[2*i+1], img[2*i]})) * 64'h100000001b3;
	load(16'd0, size);
	h2 = 0; for (int i = 0; i < 'h10000; i++) if (c0.mem.exists(i) && c0.mem[i] == {img[2*i+1], img[2*i]} && c0.mem.exists(i + 'h800000) && c0.mem[i + 'h800000] == c0.mem[i]) h2++;
	ck($sformatf("the program is in both copies in the SDRAM: %0d of %0d words", h2, 'h10000), h2 == 'h10000);
	// phrase 1 of the M6295's table, long; the rest of its ROM is what the chip model returns for a word never written
	for (int m = 0; m < 2; m++) begin
		c0.mem['h40004 + m * 'h800000] = 16'h1000; c0.mem['h40005 + m * 'h800000] = 16'h0100; c0.mem['h40006 + m * 'h800000] = 16'hF0F0;
	end
	c0.mem['h40004] = 16'h1000; c0.mem['h840004] = 16'h1000;
`ifndef TP_V25
	if (SND != "") begin fd = $fopen(SND, "rb"); size = $fread(img, fd); $fclose(fd); ck("the Z80's program", size == 32768); for (int i = 0; i < size; i++) emu.board.snd_rom.mem[i] = img[i]; end
`endif
	img[0] = 8'h12; img[1] = 8'h34; img[2] = 8'h90; img[3] = 8'h00; load(16'd254, 4);
	repeat (1000) @(posedge clk);
	ck("loaded, and the board waits", `RST); armed = 1;
	uio(16'h1E, ST, 8);
	k = 0; while (!go && k < 3000000) begin @(posedge clk); k++; end
	ck("the board starts", go);
	if (!go) begin
`ifdef TP_V25
		$display("held: loaded %b fault %b reset_sys %b fetch %b", emu.loaded, emu.load_fault, emu.reset_sys, emu.fetch_busy);
`else
		$display("held: rst_plat %b osd %b button %b hold %b; image %b id %b error %b count %h mem %b %b", emu.rst_plat, emu.status[0], emu.buttons[1], emu.board_hold, emu.loader.image_ok, emu.loader.id_valid, emu.loader.stream_error, emu.loader.count, emu.mem_initialized, emu.mem_busy);
`endif
		$finish;
	end
	frames(FRAMES);
	uio(16'h02, 128'h0111, 2); frames(1); uio(16'h02, 128'h0, 2); frames(1);
	stop = 1;                                         // what follows takes the DDR's own time
	if (fben) ck($sformatf("the turned picture: %0d dots shown, %0d words written (a queue may hold 600)", tdots - d0, nrot - r0), rset && tdots - d0 > 100000 && tdots - d0 < nrot - r0 + 600 && nrot - r0 < tdots - d0 + 600);
	n = nb; ck($sformatf("%0d interrupts, %0d bus cycles of the 68000", irq, nb), irq >= FRAMES && nb > 10000);
	ck($sformatf("sound: on for %0d of %0d clocks, %0d changes", loud, runclk, na), loud > runclk / 100 && na > 50);
	$display("INFO sdram refreshes %0d, longest gap %0d ns, mean %0d ns; DDR's longest stall %0d clocks", c0.refreshes, c0.worst_ref / 1000, c0.mean_ref(), stall_m);
	if (SAVE != 0) begin
		s = ST;
`ifdef TP_V25
		s[67] = 1; uio(16'h1E, s, 8); s[67] = 0; uio(16'h1E, s, 8);
		k = 0; while (!emu.state_claim && k < 100000) begin @(posedge clk); k++; end
		while (emu.state_claim && k < 20000000) begin @(posedge clk); k++; end
`else
		s[5] = 1; uio(16'h1E, s, 8); s[5] = 0; uio(16'h1E, s, 8);
		k = 0; while (!emu.ss_claim && k < 100000) begin @(posedge clk); k++; end
		while (emu.ss_claim && k < 20000000) begin @(posedge clk); k++; end
`endif
		h = slot_hash(32'h07c00000, n); $display("STATE %0d words %h", n, h);
		ck($sformatf("a save state: %0d words in DDR, %0d clocks", n, k), n > 5000 && k < 20000000);
		n2 = nread; f0 = fr;
`ifdef TP_V25
		s[68] = 1; uio(16'h1E, s, 8); s[68] = 0; uio(16'h1E, s, 8);
		k = 0; while (!emu.state_claim && k < 100000) begin @(posedge clk); k++; end
		while (emu.state_claim && k < 20000000) begin @(posedge clk); k++; end
		repeat (20) @(posedge clk); $display("INFO info code %0d", emu.state_info); ck("the state is taken back", nread - n2 >= n && emu.state_info == 7 && !emu.state_fault);
		s[67] = 1; uio(16'h1E, s | (128'd1 << 64), 8); s[67] = 0; uio(16'h1E, s, 8);
`else
		s[6] = 1; uio(16'h1E, s, 8); s[6] = 0; uio(16'h1E, s, 8);
		k = 0; while (!emu.ss_claim && k < 100000) begin @(posedge clk); k++; end
		while (emu.ss_claim && k < 20000000) begin @(posedge clk); k++; end
		repeat (20) @(posedge clk); $display("INFO info code %0d", emu.ss_info); ck("the state is taken back", nread - n2 >= n && emu.ss_info == 7);
`endif
		n2 = nb; stop = 0; frames(3); stop = 1; ck("the 68000 runs on", nb > n2 + 1000);
	end
	osd = 1; repeat (3000) @(posedge clk);
	upload(64); $write("UP"); for (int i = 0; i < 64; i++) $write(" %h", up[i]); $display("");
	osd = 0;
	ck($sformatf("a DDR command is held while the port is busy, %0d changed", moved), moved == 0);
	ck($sformatf("the SDRAM's limits, %0d broken", c0.errors + c1.errors), c0.errors + c1.errors == 0);
`ifdef MISTER_DE25
	if (fben) ck("no dot of the turned picture lost", !`ROTM.wq_lost);
`endif
	$display("%s toaplan_emu, %0d clocks run", wrong == 0 ? "PASS" : "FAIL", runclk); $finish; forever @(posedge clk);
end
endmodule
