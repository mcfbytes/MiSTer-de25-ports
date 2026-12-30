// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/psikyo_emu.sh: the whole emu with the real hps_io behind the OCRAM download player, made-up ROMs and two programs
// (psikyo_prog.py). Built twice, the DE25 build's text and macros and the DE10's: every signature line must agree.
//   +frames=N  +st=HEX (status)  +mod=HEX (board byte)  +bytes (the program comes byte by byte, not by the DDR)  +bad=N (byte N wrong)
//   +rl=N +wg=N  the DDR: clocks to a read's word, clocks a write keeps the port busy (DE25 text only)
`timescale 1ps/1ps
`ifdef MISTER_DE25
module de25_pll_core(input refclk, input rst, output reg outclk_0, output reg outclk_1, output reg locked);
localparam PH = 8600;                                                      // de25/core_mhz
`else
module pll(input refclk, input rst, output reg outclk_0, output reg outclk_1, output reg locked);
localparam PH = 5820;
`endif
initial begin outclk_0 = 0; forever #5820 outclk_0 = ~outclk_0; end
initial begin outclk_1 = 0; #(PH); forever #5820 outclk_1 = ~outclk_1; end
// the DE25's text takes the lock two flops later: the DE10's comes two clocks later here, so that both start in one clock
initial begin locked = 0; repeat (60) @(posedge outclk_0);
`ifndef MISTER_DE25
	repeat (2) @(posedge outclk_0);
`endif
	locked <= 1; end
endmodule

module psikyo_emu_tb;
int unsigned FRAMES = 5, BAD = 0, MOD = 2, RL = 20, WG = 0; reg BYTES = 0;
reg [127:0] OPT = 0;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1; initial begin #400000 rst = 0; end
wire vclk, hs, vs, de, cep, fben, dclk, dwe, drd; wire [7:0] r, g, b, dbe, dbc; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi;
reg dbusy = 0, drdy = 0; reg [63:0] ddo = 0;
wire [383:0] bus;
wire [15:0] dq, cq; wire [12:0] ra; wire [1:0] rba; wire rck, rcke, rcs, rras, rcas, rwe, rdml, rdmh, cq_oe;
wire coe = emu.psikyo_top.u_sdram.mem_ctrl.dq_oe;
// the DE25's chip checks every limit, its clock and its words late as the pads give them; the DE10's has another chip: data only
// (clock out and data in, 2.9 and 3.5 ns, stand in the chip's own tAC and tOH: Verilator drops a second delayed assignment)
`ifdef MISTER_DE25
psikyo_sdram_model #(.TAC(8000 + 2900), .TOH(2500 + 2900)) chip(.clk(rck),
	.cke(rcke), .cs_n(rcs), .ras_n(rras), .cas_n(rcas), .we_n(rwe), .ba(rba), .a(ra), .dqm({rdmh, rdml}), .dq_i(dq), .dq_i_oe(coe), .dq_o(cq), .dq_o_oe(cq_oe));
`else
psikyo_sdram_model #(.STRICT(0), .TAC(5400 + 3500), .TOH(2500 + 3500)) chip(.clk(rck),
	.cke(rcke), .cs_n(rcs), .ras_n(rras), .cas_n(rcas), .we_n(rwe), .ba(rba), .a(ra), .dqm({rdmh, rdml}), .dq_i(dq), .dq_i_oe(coe), .dq_o(cq), .dq_o_oe(cq_oe));
`endif
assign dq = cq_oe ? cq : 16'bZ;
// the clock pin's phase, measured
longint tc = 0; int unsigned ph = 0;
always @(posedge emu.clk_sys) tc = $time;
always @(posedge rck) ph = int'($time - tc);
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(1'b0), .PLL_REFRST(1'b0),
`endif
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(1'b0), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.SDRAM_DQ(dq), .SDRAM_A(ra), .SDRAM_BA(rba), .SDRAM_CLK(rck), .SDRAM_CKE(rcke), .SDRAM_nCS(rcs), .SDRAM_nRAS(rras), .SDRAM_nCAS(rcas),
	.SDRAM_nWE(rwe), .SDRAM_DQML(rdml), .SDRAM_DQMH(rdmh),
	.FB_EN(fben), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(dbc), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(ddo), .DDRAM_DOUT_READY(drdy), .DDRAM_WE(dwe), .DDRAM_RD(drd));

wire clk = emu.clk_sys;
int unsigned wrong = 0;
task automatic fail(input string s); wrong++; if (wrong < 12) $display("FAIL %s at %0t", s, $time); endtask
`include "tb/de25/emu_link.svh"

localparam int SIZE = 'h4000;
reg [7:0] img [0:SIZE-1], z80 [0:32767];
// ---- the DDR: the ROM at 0x30000000, the turned picture's three buffers at 0x24000000
reg [31:0] fb [0:(3<<21)-1];
wire [22:0] dk = {dad[21:0], 1'b0};
int unsigned rwait = 0, wbusy = 0, reads = 0, ndd = 0; reg rpend = 0; reg [28:0] rad;
reg go = 0, armed = 0;                                                      // armed: the files are in, the core's reset may end
always @(posedge dclk) begin
	drdy <= 0;
	if (wbusy != 0) wbusy = wbusy - 1;
	if (rpend) begin
		rwait = rwait - 1;
		if (rwait == 0) begin
			rpend = 0; drdy <= 1; reads <= reads + 1;
			for (int i = 0; i < 8; i++) ddo[8*i +: 8] <= (rad[28:25] == 4'b0011 && {rad[24:0], 3'(i)} < SIZE) ? img[{rad[24:0], 3'(i)}] : 8'hE7;
		end
	end else if (drd && !dbusy) begin rpend = 1; rwait = RL; rad = dad; if (dbc != 1) fail("a burst"); end
	if (dwe && !dbusy) begin
		if (go) ndd <= ndd + 1;
		wbusy = WG;
		if (dad[28:22] != 7'b0010010 || dk >= (3<<21)) fail("a DDR write outside the buffers");
		if (dbe[0]) fb[dk] = ddi[31:0]; if (dbe[4]) fb[dk | 23'd1] = ddi[63:32];
	end
	dbusy <= wbusy != 0;
end

// ---- the running machine, signed on every clk_sys from the moment the core's reset is released
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325;
int unsigned runclk = 0, fr = 0, pix = 0, lit = 0, loud = 0, cpuwr = 0, ymwr = 0, sprdots = 0, irqs = 0, nmis = 0, late = 0;
reg vs_q = 0, ymw_q = 0, lw_q = 0;
// the frame is counted before the effects: with one on, upstream's text gives no VS (de25/NOTES.md, "Upstream's own faults")
wire vsn = emu.arcade_video.video_mixer.vs_g;
`define T emu.psikyo_top
`define C emu.psikyo_top.u_core.u_cpu
`define S emu.psikyo_top.u_sound
wire [191:0] now = {`C.a32, `C.cpu_clkena, `C.rom_req, `C.rom_valid, {16{`C.rom_valid}} & `C.rom_data, `C.workram_wdata, `C.workram_wel, `C.workram_weh, `C.spriteram_wel, `C.palette_wel, `C.latch_write,
	`S.a, `S.d_out, `S.di, `S.wr_n, `S.rd_n, `S.nmi_n, `S.ym_irq_n, `T.l0_gfxrom_req, `T.l1_gfxrom_req, `T.sp_gfxrom_req, `T.sp_gfxrom_valid, `T.sp_gfxrom_addr, `T.sp_lut_addr, `T.adpcma_rom_valid, `T.adpcmb_rom_valid};
always @(posedge clk) begin
	if (!go && armed && emu.reset === 1'b0 && `T.core_reset === 1'b0) go <= 1;
	if (go) begin
		runclk <= runclk + 1;
		sig  <= (sig ^ now[63:0] ^ {now[126:64], 1'b0} ^ {now[191:127], 1'b0}) * 64'h100000001b3 + (sig >> 47);
		asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
		if (al != 0 && al != 16'hFFFF) loud <= loud + 1;
		if (`C.workram_wel) cpuwr <= cpuwr + 1;
		ymw_q <= `S.ym_wr; if (`S.ym_wr && !ymw_q) ymwr <= ymwr + 1;
		if (`C.latch_write) nmis <= nmis + 1;
		if (`T.adpcma_late) late <= late + 1;
		if (runclk % 100000 == 0) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
	end
end
reg done = 0, started = 0;
task automatic fbsum(); longint unsigned h; h = 64'hcbf29ce484222325;
	if (!started) begin started = 1; for (int i = 0; i < (3<<21); i++) fb[i] = 0; return; end        // the first frame has no start address, on the DE10 too
	for (int i = 0; i < (3<<21); i++) if (fb[i] != 0) h = (h ^ {9'd0, 23'(i), fb[i]}) * 64'h100000001b3 + (h >> 47);
	$display("FB frame %0d: %h", fr, h);
endtask
always @(posedge vclk) if (go) begin
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);
	if (cep) begin
		vs_q <= vsn;
		if (de && done) begin done <= 0; if (ndd != 0) fbsum(); end           // the next frame's first dot: the last words are out
		if (de) begin pix <= pix + 1; if ({r, g, b} != 0) lit <= lit + 1; end
		if (vsn && !vs_q) begin fr <= fr + 1; done <= 1; $display("PIC frame %0d: %0d pixels, %0d lit", fr, pix, lit); pix <= 0; end
	end
end
function automatic [15:0] mix(input int unsigned a); int unsigned x; x = a * 32'h9E3779B1; mix = x[31:16] ^ x[15:0]; endfunction

int unsigned step = 0;
initial begin
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("st=%h", OPT)); void'($value$plusargs("mod=%h", MOD)); void'($value$plusargs("bad=%d", BAD));
	void'($value$plusargs("rl=%d", RL)); void'($value$plusargs("wg=%d", WG)); BYTES = $test$plusargs("bytes");
	$readmemh("rom.hex", img); $readmemh("z80.hex", z80);
	if (BAD != 0) img[BAD] = ~img[BAD];
	#1; for (int i = 0; i < (1<<24); i++) chip.mem[i] = mix(i);               // tiles, sprites, samples; no program yet
	for (int i = 0; i < 16384; i++) chip.mem[(32'h200000 >> 1) + i] = {z80[2*i+1], z80[2*i]};
	for (int i = 0; i < SIZE / 2; i++) chip.mem[i] = 16'hE7E7;
	repeat (100) @(posedge clk);
	status(128'd1 | OPT);                                                     // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	file[0] = 8'(MOD); for (int i = 1; i < 48; i++) file[i] = 8'(i * 37); load(16'd1, (MOD & 8) != 0 ? 48 : 1, 0);
	for (int i = 0; i < 8; i++) file[i] = 8'hFF; load(16'd254, 8, 0);
	for (int i = 0; i < SIZE; i++) file[i] = img[i];
	load(16'd0, BYTES ? SIZE : 0, 0);
	// the score table: 32 bytes at FE0200, 5A .. A5, then a saved table
	file[0:23] = '{8'h00, 8'h00, 8'h40, 8'h00, 8'h03, 8'hFF, 8'h00, 8'h02, 8'h00, 8'h02, 8'h00, 8'h01, 8'h00, 8'h0F, 8'h10, 8'h00, 8'h00, 8'hFE, 8'h02, 8'h00, 8'h20, 8'h5A, 8'hA5, 8'h00};
	load(16'd3, 24, 0);
	for (int i = 0; i < 32; i++) file[i] = i == 0 ? 8'h5A : i == 31 ? 8'hA5 : 8'(i * 11 + 3);
	load(16'd4, 32, 0);
	armed = 1; reads = 0;
	status(OPT);
	while (fr < FRAMES) begin
		repeat (90000) @(posedge clk);
		step++;
		pad(step[0], {$urandom} & 32'h00000FFF);
		if (step == 30) begin longint unsigned h; int same; save(16'd4, 32);
			h = 64'hcbf29ce484222325; same = 0;
			for (int i = 0; i < 32; i++) begin h = (h ^ got[i]) * 64'h100000001b3 + (h >> 47); if (got[i][7:0] === file[i]) same++; end
			$display("SAVE %0d of 32 bytes as the file that was loaded, hash %h", same, h);
			if (same < 30) fail("the scores read back"); end
	end
	if (BAD == 0) begin
		if (cpuwr < 1000) fail("the main CPU does not run");
		if (ymwr < 60) fail("the sound CPU does not run");
		if (nmis < 5) fail("no sound latch");
		if (lit < 100000) fail("the picture is empty");
		if (loud < 1000) fail("no sound");
		if (OPT[49:47] != 0 && FRAMES > 3 && ndd < 10000 && OPT[46:44] == 0) fail("no turned picture");   // with an effect there is none: no VS (de25/NOTES.md)
		if (step < 30) fail("the run was too short for the scores");
		for (int i = 0; i < SIZE; i++) if (chip.mem[i/2][8*(i%2) +: 8] !== img[i]) begin fail("the program in the SDRAM"); break; end
		if (!BYTES && reads != 'h8000 / 8) fail($sformatf("the loader's reads: %0d", reads));
	end
	if (chip.errors != 0) fail("the SDRAM's limits");
	$display("BENCH the clock pin is %0d ps behind the clock", ph);
`ifdef MISTER_DE25
	if (ph != 8600) fail("the bench's phase");
`endif
	$display("END %0d clocks, %0d work RAM writes, %0d sound chip writes, %0d latch writes, sound on %0d clocks, %0d DDR writes, %0d SDRAM reads, %0d late samples", runclk, cpuwr, ymwr, nmis, loud, ndd, chip.reads, late);
	$display("%s: psikyo_emu", wrong == 0 ? "PASS" : "FAIL");
	$finish;
end
endmodule
