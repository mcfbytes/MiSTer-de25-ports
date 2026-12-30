// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/mcr_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, made-up ROMs and two Z80 programs
// (mcr_prog.py). Built twice, the DE25 build's text and macros and the DE10's: every signature line must agree.
//   +frames=N  +st=HEX (status bits)  +mod=N  +bg (the background picture is loaded)  +bad=N (byte N of the image is wrong)
`timescale 1ps/1ps
// 40 and 80 MHz with their edges together
module tb_clocks(output reg c40, output reg c80);
integer n = 0;
initial begin c40 = 0; c80 = 0; forever begin #6250; n = n + 1; c80 = n[0]; c40 = n[1]; end end
endmodule
`ifdef MISTER_DE25
module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output reg outclk_2, output reg outclk_3, output locked);
tb_clocks c(.c40(outclk_0), .c80(outclk_1));
always @(outclk_1) outclk_2 <= #4750 outclk_1;                            // de25/core_mhz
always @(outclk_2) outclk_3 <= #1750 outclk_2;                            // 6500: in two steps, for Verilator moves an edge that waits longer than half a clock
assign locked = 1'b1;
endmodule
`else
module pll(input refclk, input rst, output outclk_0, output outclk_1, output locked);
tb_clocks c(.c40(outclk_0), .c80(outclk_1));
assign locked = 1'b1;
endmodule
`endif

module mcr_emu_tb;
int unsigned FRAMES = 6, BAD = 0, MOD = 0, BG = 0;
reg [31:0] OPT = 0;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1; initial begin #400000 rst = 0; end
wire vclk, hs, vs, de, cep, fben, dclk, dwe, drd; wire [7:0] r, g, b, dbe; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi;
wire [383:0] bus;
// the SDRAM: the DE25's chip with every limit checked; for the DE10's text data only, clocked half a period after the controller
wire [15:0] dq, cq; wire [12:0] ra; wire [1:0] rba; wire rck, rcke, rcs, rras, rcas, rwe, rdml, rdmh, cq_oe;
`ifdef MISTER_DE25
mcr_sdram_model #(.DI(3000)) chip(.clk_pin(rck), .dq_i_oe(emu.sdram.dq_oe),
`else
mcr_sdram_model #(.STRICT(0), .TAC(5400), .TOH(2700), .DI(5000)) chip(.clk_pin(!emu.clk_80m), .dq_i_oe(rwe === 1'b0),
`endif
	.cke(rcke), .cs_n(rcs), .ras_n(rras), .cas_n(rcas), .we_n(rwe), .ba(rba), .a(ra), .dqm({rdmh, rdml}), .dq_i(dq), .dq_o(cq), .dq_o_oe(cq_oe));
assign dq = cq_oe ? cq : 16'bZ;
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(1'b0), .PLL_REFRST(1'b0),
`endif
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(1'b0), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.SDRAM_DQ(dq), .SDRAM_A(ra), .SDRAM_BA(rba), .SDRAM_CLK(rck), .SDRAM_CKE(rcke), .SDRAM_nCS(rcs), .SDRAM_nRAS(rras), .SDRAM_nCAS(rcas),
	.SDRAM_nWE(rwe), .SDRAM_DQML(rdml), .SDRAM_DQMH(rdmh),
	.FB_EN(fben), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(1'b0), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0), .DDRAM_WE(dwe), .DDRAM_RD(drd));

// ---- the link: the download player's frames, and the status and pad words straight on the bus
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
int unsigned wrong = 0;
task automatic fail(input string s); wrong++; if (wrong < 12) $display("FAIL %s at %0t", s, $time); endtask
task automatic entry(input head, input [31:0] d); int k;
	w_v <= 1; w_head <= head; w_d <= d; @(posedge clk); w_v <= 0; @(posedge clk);
	k = 0; while (!a_go) begin @(posedge clk); k++; if (k > 90000000) begin $display("FAIL the player stands still"); $finish; end end
endtask
reg [15:0] fw [0:257];
task automatic frame(input int n);
	entry(1, {8'd0, n[0], 5'd0, 2'd1, 2'd0, 14'd0} | ((n + 1) >> 1));
	for (int j = 0; j < n; j += 2) entry(0, {(j + 1 < n) ? fw[j+1] : 16'd0, fw[j]});
endtask
localparam int SIZE = 'h1C000, BGSIZE = 'h8000;
reg [7:0] img [0:SIZE-1], bgi [0:BGSIZE-1], file [0:4095], got [0:4095];
task automatic load(input [7:0] ix, input int size, input int rom); int n;
	fw[0] = 16'h55; fw[1] = {8'd0, ix}; frame(2);
	fw[0] = 16'h53; fw[1] = 16'h0001; frame(2);
	for (int p = 0; p < size; p += n) begin
		n = (size - p > 256) ? 256 : size - p;
		fw[0] = 16'h54; for (int i = 0; i < n; i++) fw[i+1] = {8'd0, rom == 1 ? img[p+i] : rom == 2 ? bgi[p+i] : file[p+i]};
		frame(n + 1);
	end
	fw[0] = 16'h53; fw[1] = 16'h0000; frame(2);
	repeat (40) @(posedge clk);
endtask
task automatic words(input int n);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	for (int i = 0; i < n; i++) begin io_d <= fw[i]; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (3) @(posedge clk); end
	io_en <= 0; repeat (6) @(posedge clk);
endtask
task automatic status(input [31:0] v); for (int i = 0; i < 9; i++) fw[i] = 0; fw[0] = 16'h1e; fw[1] = v[15:0]; fw[2] = v[31:16]; words(9); endtask
task automatic pad(input int which, input [31:0] v); fw[0] = 16'h02 + which; fw[1] = v[15:0]; fw[2] = v[31:16]; words(3); endtask
task automatic fp(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); while (bus[37]) @(posedge clk); repeat (2) @(posedge clk); endtask
task automatic save(input [7:0] ix, input int size);                                     // the save file read back into got
	@(posedge clk) fp_en <= 1; repeat (3) @(posedge clk); fp(16'h55); fp({8'd0, ix}); fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h53); fp(16'h00AA); fp_en <= 0; repeat (6) @(posedge clk); while (bus[37]) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h54);
	for (int i = 0; i < size; i++) begin fp(16'h0); got[i] = bus[7:0]; end
	fp_en <= 0; repeat (6) @(posedge clk);
	fp_en <= 1; repeat (3) @(posedge clk); fp(16'h53); fp(16'h0000); fp_en <= 0; repeat (6) @(posedge clk);
endtask

// ioctl_din is not signed: with one clock a port b read is there half a clock earlier; the bytes Main reads are compared (SAVE)
// ---- the running machine, signed on every clk_sys from the moment the reset is released
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, fr = 0, pix = 0, lit = 0, loud = 0, ndd = 0, mainwr = 0, sndwr = 0, bgdots = 0;
reg go = 0, vs_q = 0, mwr_q = 1, swr_q = 1;
`define M emu.mcr2
`define S emu.mcr2.sound_board
wire [127:0] now = {`M.cpu_addr, `M.cpu_do, `M.cpu_di, `M.cpu_wr_n, `M.cpu_rd_n, `M.cpu_mreq_n, `M.cpu_ioreq_n, `M.cpu_irq_n,
	`S.cpu_addr, `S.cpu_do, `S.cpu_wr_n, `S.cpu_irq_n, `S.ssio_status, `S.div_c12, `S.snd_1, 1'b0};
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[126:64], 1'b0} ^ {emu.pic_data, 32'd0}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	if (al != 0 && al != 16'hFFFF) loud <= loud + 1;
	mwr_q <= `M.cpu_wr_n; if (mwr_q && !`M.cpu_wr_n) mainwr <= mainwr + 1;
	swr_q <= `S.cpu_wr_n; if (swr_q && !`S.cpu_wr_n) sndwr <= sndwr + 1;
	if (emu.pic_data != 0) bgdots <= bgdots + 1;
	if (runclk % 100000 == 0) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
end
// the turned picture is compared as the DDR holds it when a frame is done: the DE25 form writes two dots at once (mcr_rotate_a5.sv)
reg [31:0] ddr [0:(3<<21)-1];
wire [22:0] dk = {dad[21:0], 1'b0};
reg done = 0, started = 0;
task automatic fbsum(); longint unsigned h; h = 64'hcbf29ce484222325;
	if (!started) begin                                                        // the first frame has no start address, on the DE10 too
		started = 1; for (int i = 0; i < (3<<21); i++) ddr[i] = 0; return; end
	for (int i = 0; i < (3<<21); i++) if (ddr[i] != 0) h = (h ^ {9'd0, 23'(i), ddr[i]}) * 64'h100000001b3 + (h >> 47);
	$display("FB frame %0d: %h", fr, h);
endtask
always @(posedge vclk) if (dwe) begin
	if (go) ndd <= ndd + 1;
	if (dad[28:22] != 7'b0010010 || dk >= (3<<21)) fail("a DDR write outside the buffers");
	if (dbe[0]) ddr[dk] = ddi[31:0]; if (dbe[4]) ddr[dk | 23'd1] = ddi[63:32];
end
always @(posedge vclk) if (go) begin
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);
	if (drd) fail("a DDR read");
	if (cep) begin
		vs_q <= vs;
		if (de && done) begin done <= 0; if (ndd != 0) fbsum(); end           // the next frame's first dot: the last words are out
		if (de) begin pix <= pix + 1; if ({r, g, b} != 0) lit <= lit + 1; end
		if (vs && !vs_q) begin fr <= fr + 1; done <= 1; $display("PIC frame %0d: %0d pixels, %0d lit", fr, pix, lit); pix <= 0; end
	end
end

int unsigned step = 0;
initial begin
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("st=%h", OPT)); void'($value$plusargs("mod=%d", MOD)); void'($value$plusargs("bad=%d", BAD));
	BG = $test$plusargs("bg");
	$readmemh("rom.hex", img); $readmemh("bg.hex", bgi);
	if (BAD != 0) img[BAD] = ~img[BAD];
	repeat (100) @(posedge clk);
	status(32'd1 | OPT);                                                       // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	file[0] = MOD; load(8'd1, 1, 0);
	file[0] = 8'h00; file[1] = 8'h00; load(8'd254, 2, 0);
	fw[0] = 16'h31; fw[1] = 16'h8003; words(2);                                // the SDRAM's size, which switches the background on
	load(8'd0, SIZE, 1);
	if (BG) load(8'd2, BGSIZE, 2);
	for (int i = 0; i < 2048; i++) file[i] = 8'(i * 7 + (i >> 5));             // the save file
	load(8'd4, 2048, 0);
	repeat (70000) @(posedge clk);                                             // the core's own second reset
	status(OPT);
	go = 1;
	while (fr < FRAMES) begin
		repeat (90000) @(posedge clk);
		step++;
		pad(step[0], {$urandom} & 32'hC0001C3F);
		if (step == 9) begin for (int i = 0; i < 2048; i++) file[i] = 8'(i * 3 + 1); load(8'd4, 2048, 0); end   // a save file while the game runs
		if (step == 14) begin longint unsigned h; int same; save(8'd4, 2048);
			h = 64'hcbf29ce484222325; same = 0;
			for (int i = 0; i < 2048; i++) begin h = (h ^ got[i]) * 64'h100000001b3 + (h >> 47); if (got[i] === file[i]) same++; end
			$display("SAVE %0d of 2048 bytes as the file that was loaded, hash %h", same, h);
			if (same < 1000) fail("the save read back"); end
	end
	if (BAD == 0) begin
		if (mainwr < 1000) fail("the main CPU does not run");
		if (sndwr < 1000) fail("the sound CPU does not run");
		if (lit < 10000) fail("the picture is empty");
		if (loud < 1000) fail("no sound");
		if (step < 14) fail("the run was too short for the save");
		if (!OPT[2] && MOD < 2 && ndd < 10000) fail("no turned picture");
		if (BG && bgdots < 10000) fail("no background picture");
	end
	if (chip.errors != 0) fail("the SDRAM's limits");
	begin
	end
	$display("END %0d clocks, %0d main writes, %0d sound writes, sound on %0d clocks, %0d DDR writes, %0d SDRAM reads", runclk, mainwr, sndwr, loud, ndd, chip.reads);
	$display("%s: mcr_emu", wrong == 0 ? "PASS" : "FAIL");
	$finish;
end
endmodule
