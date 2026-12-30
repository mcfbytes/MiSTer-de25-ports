// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/nmk16_emu.sh: the whole emu with the real hps_io behind the OCRAM download player and a made-up board (nmk16_prog.py). The parts
// arrive in the .mra's order: the game's id, the ROM (length only, its bytes lie in the DDR as Main puts them there), the V-PROM, the DIPs.
// +frames=N  +st=HEX  +ss (savestate kept and brought back)  +bad=N (byte N of the ROM wrong)  +rl=N +wg=N (the DDR's clocks)
`timescale 1ps/1ps
`ifndef FAM
`define FAM 0
`endif
module nmk16_emu_tb;
localparam int F = `FAM;                                    // 0 afega, 1 gunnail, 2 macross2, 3 raphero
localparam [23:0] RAM = F == 0 ? 24'h0C0000 : F == 1 ? 24'h0F0000 : 24'h1F0000;
localparam int SND = F == 0 ? 'h40000 : 'h80000;
int unsigned FRAMES = 4, BAD = 0, RL = 20, WG = 0; reg SS = 0;
reg [127:0] OPT = 0;
// the board's start: PLL_REFCLK runs from user mode, CLK_50M from the fabric's release, later (sys/de25/sys_top_de25.sv)
reg clkbr = 0; always #10000 clkbr = ~clkbr;
reg clk50 = 0; initial begin #2000000; forever #10000 clk50 = ~clk50; end
reg rst = 1; initial begin #2400000 rst = 0; end
reg rstbr = 1; initial begin #100000 rstbr = 0; end
localparam int VIDN = F == 2 ? 112 : 96; int nv = 0; always @(posedge vclk) nv++;
initial begin
	#2010000 if (nv != 0) fail("the video clock runs before the release");
	#1000000 nv = 0; #10000000 if (nv < 10 * VIDN - 2 || nv > 10 * VIDN + 2) begin fail($sformatf("the video clock: %0d edges in 10 us", nv)); $finish; end
end
wire vclk, hs, vs, de, cep, fben, dclk, dwe, drd; wire [7:0] r, g, b, dbe, dbc; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi;
reg dbusy = 0, drdy = 0; reg [63:0] ddo = 0;
wire [383:0] bus;
wire [15:0] dq, cq; wire [12:0] ra; wire [1:0] rba; wire rck, rcke, rcs, rras, rcas, rwe, rdml, rdmh, cq_oe;
wire coe = emu.sdram_inst.sdram_dq_oe;
// clock out and data in stand in the chip's tAC and tOH: Verilator drops a second delayed assignment
`ifdef MISTER_DE25
nmk16_emu_chip #(.CL(3), .BL(1), .TAC(5500 + 2900), .TOH(2500 + 2900)) chip(.clk(rck),
`else
nmk16_emu_chip #(.CL(3), .BL(1), .STRICT(0), .TAC(5400 + 3500), .TOH(2700 + 3500)) chip(.clk(rck),
`endif
	.cke(rcke), .cs_n(rcs), .ras_n(rras), .cas_n(rcas), .we_n(rwe), .ba(rba), .a(ra), .dqm({rdmh, rdml}), .dq_i(dq), .dq_i_oe(coe), .dq_o(cq), .dq_o_oe(cq_oe));
assign dq = cq_oe ? cq : 16'bZ;
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(clkbr), .PLL_REFRST(rstbr),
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

// ---- the DDR: the ROM at 0x30000000, the turned picture at 0x24000000, one savestate at 0x3E000000
reg [31:0] fb [0:(3<<21)-1]; reg [63:0] st [0:(1<<19)-1]; reg [7:0] img [0:'h5FFF];
wire [22:0] dk = {dad[21:0], 1'b0};
int unsigned rwait = 0, wbusy = 0, nrom = 0, ndd = 0, nst = 0; reg rpend = 0; reg [28:0] rad;
reg go = 0;
always @(posedge dclk) begin
	drdy <= 0;
	if (wbusy != 0) wbusy = wbusy - 1;
	if (rpend) begin
		rwait = rwait - 1;
		if (rwait == 0) begin rpend = 0; drdy <= 1;
			if (rad[28:19] == 10'h0F8) ddo <= st[rad[18:0]]; else begin nrom <= nrom + 1; for (int i = 0; i < 8; i++) ddo[8*i +: 8] <= rad[15:0] < 16'h0C00 ? img[{rad[11:0], 3'(i)}] : 8'hEE; end end
		if (drd && !dbusy) fail("a second DDR read");
	end else if (drd && !dbusy) begin rpend = 1; rwait = RL; rad = dad; if (dbc != 1 || (dad[28:19] != 10'h0F8 && dad[28:16] != 13'h0600)) fail("a DDR read"); end
	if (dwe && !dbusy) begin
		wbusy = WG; if (dbc != 1) fail("a burst");
		if (dad[28:19] == 10'h0F8) begin nst <= nst + 1; for (int i = 0; i < 8; i++) if (dbe[i]) st[dad[18:0]][8*i +: 8] = ddi[8*i +: 8]; end
		else begin
			if (go) ndd <= ndd + 1;
			if (dad[28:22] != 7'b0010010 || dk >= (3<<21)) fail("a DDR write outside the buffers");
			if (dbe[0]) fb[dk] = ddi[31:0]; if (dbe[4]) fb[dk | 23'd1] = ddi[63:32];
		end
	end
	dbusy <= wbusy != 0;
end

// ---- the running machine, signed on every clk_sys from the release on
`define K emu.core
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, psig = 0;
int unsigned runclk = 0, fr = 0, pix = 0, lit = 0, loud = 0, cpuwr = 0, irqs = 0; reg vs_q = 0, as_q = 1; reg [15:0] al_q = 0;
wire [127:0] now = {`K.eab, `K.oEdb, `K.iEdb, `K.ASn, `K.eRWn, `K.LDSn, `K.UDSn, `K.DTACKn, `K.IPL0n, `K.IPL1n, `K.IPL2n,
	emu.sd0_req, emu.sd1_req, emu.sd2_req, emu.sd3_req, emu.sd0_ack, emu.sd1_ack, emu.sd2_ack, emu.sd3_ack, emu.sd0_addr[16:1], emu.sd1_addr[16:1], emu.sd3_addr[16:1]};
// the main CPU's words at RAM + 0x100, taken from its bus
reg [15:0] sh [0:31];
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[126:64], 1'b0}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	al_q <= al; if (al != al_q) loud <= loud + 1;
	as_q <= `K.ASn;
	if (!`K.ASn && !`K.eRWn && !`K.DTACKn && {`K.eab, 1'b0} >> 6 == (RAM >> 6) + 24'd4) begin
		if (!`K.UDSn) sh[`K.eab[5:1]][15:8] <= `K.oEdb[15:8];
		if (!`K.LDSn) sh[`K.eab[5:1]][7:0]  <= `K.oEdb[7:0]; end
	if (as_q && !`K.ASn && !`K.eRWn) cpuwr <= cpuwr + 1;
	if (as_q && !`K.ASn && `K.iack_cycle) irqs <= irqs + 1;
	if (runclk % 100000 == 0) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
end
reg fbd = 0; longint t_vs = 0, per = 0;
always @(posedge vclk) if (go && cep) begin
	vs_q <= vs; vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);
	if (de) begin pix <= pix + 1; if ({r, g, b} != 0) lit <= lit + 1; psig <= (psig ^ {40'd0, r, g, b}) * 64'h100000001b3 + (psig >> 47); end
	if (vs && !vs_q) begin
		fr <= fr + 1; per = $time - t_vs; t_vs = $time;
		$display("PIC frame %0d: %0d pixels %h", fr, pix, psig); pix <= 0; psig <= 0;
		if (fben && fr > 1) begin longint unsigned h; h = 64'hcbf29ce484222325;
			if (fbd) begin for (int i = 0; i < (3<<21); i++) if (fb[i] != 0) h = (h ^ {9'd0, 23'(i), fb[i]}) * 64'h100000001b3 + (h >> 47); $display("FB frame %0d: %h", fr, h); end
			else for (int i = 0; i < (3<<21); i++) fb[i] = 0;                  // the first frame has no start address, on the DE10 too
			fbd = 1; end
	end
end
function automatic [15:0] mix(input int unsigned a); int unsigned x; x = a * 32'h9E3779B1; mix = x[31:16] ^ x[15:0]; endfunction
// what Main sends for a part with an address: the length, no data
task automatic ddrload(input int size);
	fw[0] = 16'h55; fw[1] = 0; frame(2);
	fw[0] = 16'h53; fw[1] = 1; fw[2] = size[15:0]; fw[3] = size[31:16]; frame(4);
	fw[0] = 16'h53; fw[1] = 0; frame(2);
endtask

int unsigned step = 0;
initial begin reg [7:0] snd [0:'h1FFFF]; reg [7:0] prom [0:255];
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("st=%h", OPT)); void'($value$plusargs("bad=%d", BAD));
	void'($value$plusargs("rl=%d", RL)); void'($value$plusargs("wg=%d", WG)); SS = $test$plusargs("ss");
	$readmemh("rom.hex", img); $readmemh("snd.hex", snd); $readmemh("prom.hex", prom); if (BAD != 0) img[BAD] = ~img[BAD];
	#1; for (int i = 0; i < (1<<24); i++) chip.mem[i] = mix(i);               // tiles, sprites and samples; the program comes by the loader
	for (int i = 0; i < 'h10000; i++) chip.mem[SND / 2 + i] = {snd[2*i + 1], snd[2*i]};
	if (F == 1) for (int i = 'h48000; i < 'h4A000; i++) chip.mem[i] = 0;      // the NMK004's and the protection's boot code: nothing but NOP
	repeat (4000) @(posedge clk);
	status(128'd1 | OPT);                                                     // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	repeat (20000) @(posedge clk);
	if (F != 3) begin file[0] = F == 0 ? 8'h17 : 8'h00; load(16'd2, 1, 0); end
	ddrload('h6000);
	for (int i = 0; i < 256; i++) file[i] = prom[i]; load(16'd1, 256, 0);
	for (int i = 0; i < 8; i++) file[i] = i < 2 ? 8'hFF : 8'h00; if (F == 0) file[2] = 8'h17; load(16'd254, 8, 0);
	repeat (4000) @(posedge clk);
	if (emu.ioctl_download !== 1'b0) fail("the load has not ended");
	status(OPT);
	wait (emu.reset === 1'b0); @(posedge clk); go = 1;
	while (fr < FRAMES) begin
		repeat (40000) @(posedge clk);
		step++;
		pad(step[0], {$urandom} & 32'h000000FF);
		if (SS && step == 20) begin status(OPT | (128'd1 << 42)); status(OPT); end                         // save
		if (SS && step == 60) begin
			if (nst < 10000) fail($sformatf("the savestate: %0d words", nst));
			status(OPT | (128'd1 << 43)); status(OPT); end                                                   // restore
	end
	if (BAD == 0) begin
		if (cpuwr < 1000) fail("the main CPU does not run");
		if (irqs < FRAMES) fail("no interrupts");
		if (lit < 100000) fail("the picture is empty");
		if ((F == 0 || F == 2) && loud < 200) fail("no sound");
		if (fben && ndd < 10000) fail("no turned picture");
		if (sh[12] < 5) fail("the program's loop");
		if (sh[10] != 0) fail($sformatf("the program read %0d wrong words", sh[10]));
		for (int i = 0; i < 'h6000; i++) if (chip.mem[i/2][8*(i%2) +: 8] !== img[i]) begin fail($sformatf("the program in the SDRAM, byte %0h", i)); break; end
	end
	if (nrom != 'h6000 / 8) fail($sformatf("%0d words of ROM read from the DDR", nrom));
`ifdef MISTER_DE25
	begin int bad, lit2; bad = 0; lit2 = 0;                                    // the sprite DMA's copy against the RAM
		for (int i = 0; i < 2048; i++) begin
			if ({emu.core.sprram_hi[i], emu.core.sprram_lo[i]} !== {emu.core.mainram_hi[15'h4000 + i], emu.core.mainram_lo[15'h4000 + i]}) bad++;
			if ({emu.core.sprram_hi[i], emu.core.sprram_lo[i]} != 0) lit2++;
		end
		if (bad != 0 || lit2 < 100) fail($sformatf("the sprite DMA's copy: %0d words differ, %0d are not 0", bad, lit2));
	end
`endif
	if (chip.errors != 0) fail("the SDRAM's limits");
	$display("END %0d clocks, %0d frames, %0d loops, %0d interrupts, %0d CPU writes, %0d sound changes, %0d lit pixels, a frame %0d ns, %0d DDR writes, %0d savestate words, %0d SDRAM reads, %0d refreshes",
		runclk, sh[0], sh[12], irqs, cpuwr, loud, lit, per / 1000, ndd, nst, chip.reads, chip.refreshes);
	$display("%s: nmk16_emu", wrong == 0 ? "PASS" : "FAIL");
	$finish;
end
initial begin #(64'd900000000000); $display("FAIL the bench never ended"); $finish; end
endmodule
