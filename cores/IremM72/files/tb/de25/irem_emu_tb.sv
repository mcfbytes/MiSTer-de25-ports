// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/irem_emu.sh: the whole emu with the real hps_io behind the OCRAM download player and a made-up board (irem_prog.py).
// +rate=0..3 (the menu's Video Timing, set before the release)  +turn (rate 3, 2, 0, 1 in the running machine)  +frames=N  +st=HEX
// +ss (savestate kept, work RAM spoilt, state brought back)  +bad=N (byte N of the file wrong)  +rl=N +wg=N (the DDR's clocks)
`timescale 1ps/1ps
`ifndef MISTER_DE25
// the DE10's PLL and its reconfiguration port: the rate follows the M counter's word
module pll_cfg(input mgmt_clk, input mgmt_reset, output mgmt_waitrequest, input mgmt_read, output [31:0] mgmt_readdata, input mgmt_write,
	input [5:0] mgmt_address, input [31:0] mgmt_writedata, output [63:0] reconfig_to_pll, input [63:0] reconfig_from_pll);
reg [1:0] r = 0, w = 0;
always @(posedge mgmt_clk) if (mgmt_write) begin
	if (mgmt_address == 4) w <= mgmt_writedata == 32'h1818 ? 2'd0 : mgmt_writedata == 32'h25b5a ? 2'd1 : mgmt_writedata == 32'h22221 ? 2'd2 : 2'd3;
	if (mgmt_address == 2) r <= w;
end
assign reconfig_to_pll = {62'd0, r}, mgmt_waitrequest = 0, mgmt_readdata = 0;
endmodule
module pll(input refclk, input rst, output reg outclk_0, output reg outclk_1, output reg locked, input [63:0] reconfig_to_pll, output [63:0] reconfig_from_pll);
int n = 0, h, d; reg outclk_2 = 0;                       // outclk_2: the DE25's SDRAM pin clock, for the lock arm
always_comb d = reconfig_to_pll[1:0] == 1 ? 2023 : reconfig_to_pll[1:0] == 2 ? 1774 : 2084;
always_comb h = reconfig_to_pll[1:0] == 1 ? 5027 : reconfig_to_pll[1:0] == 2 ? 4776 : 5208;
initial begin {outclk_0, outclk_1} = 0; forever begin #(d); outclk_2 = !outclk_0; #(h - d); outclk_0 = !outclk_0; n = (n + 1) % 6; if (n == 1) outclk_1 = 1; else if (n == 4) outclk_1 = 0; end end
initial begin locked = 0; #2000000 locked = 1; end
assign reconfig_from_pll = 0;
endmodule
`endif

module irem_emu_tb;
int unsigned SP = 100000, DB = 2000000000, FRAMES = 5, BAD = 0, RATE = 0, RL = 20, WG = 0; reg TURN = 0, SS = 0;
reg [127:0] OPT = 0;
reg clk50 = 0; always #10000 clk50 = ~clk50;
reg rst = 1; initial begin #400000 rst = 0; end
wire vclk, hs, vs, de, cep, fben, dclk, dwe, drd; wire [7:0] r, g, b, dbe, dbc; wire [15:0] al, ar; wire [28:0] dad; wire [63:0] ddi;
reg dbusy = 0, drdy = 0; reg [63:0] ddo = 0;
wire [383:0] bus;
wire [15:0] dq, cq; wire [12:0] ra; wire [1:0] rba; wire rck, rcke, rcs, rras, rcas, rwe, rdml, rdmh, cq_oe;
// clock out and data in, 2.9 ns, stand in the chip's tAC and tOH: Verilator drops a second delayed assignment
`ifdef SDR25
wire coe = `SDR25.dq_oe;
`ifdef MISTER_DE25
localparam STRICT = 1;
`else
localparam STRICT = 0;                      // upstream's text gives the controller no start-up time
`endif
irem_emu_chip #(.CL(3), .STRICT(STRICT), .TAC(5500 + 2900), .TOH(2500 + 2900)) chip(.clk(rck),
`else
wire coe = emu.sdram.dq10_oe;
irem_emu_chip #(.CL(3), .STRICT(0), .TAC(5400 + 3500), .TOH(2700 + 3500)) chip(.clk(rck),
`endif
	.cke(rcke), .cs_n(rcs), .ras_n(rras), .cas_n(rcas), .we_n(rwe), .ba(rba), .a(ra), .dqm({rdmh, rdml}), .dq_i(dq), .dq_i_oe(coe), .dq_o(cq), .dq_o_oe(cq_oe));
assign dq = cq_oe ? cq : 16'bZ;
emu emu (.CLK_50M(clk50), .RESET(rst), .HPS_BUS(bus),
`ifdef MISTER_DE25
	.PLL_REFCLK(clk50), .PLL_REFRST(rst),
`endif
	.CLK_VIDEO(vclk), .CE_PIXEL(cep), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de), .AUDIO_L(al), .AUDIO_R(ar),
	.CLK_AUDIO(1'b0), .OSD_STATUS(1'b0), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0),
	.SDRAM_DQ(dq), .SDRAM_A(ra), .SDRAM_BA(rba), .SDRAM_CLK(rck), .SDRAM_CKE(rcke), .SDRAM_nCS(rcs), .SDRAM_nRAS(rras), .SDRAM_nCAS(rcas),
	.SDRAM_nWE(rwe), .SDRAM_DQML(rdml), .SDRAM_DQMH(rdmh),
	.FB_EN(fben), .FB_VBL(1'b0), .FB_LL(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(dbc), .DDRAM_ADDR(dad), .DDRAM_DIN(ddi), .DDRAM_BE(dbe), .DDRAM_DOUT(ddo), .DDRAM_DOUT_READY(drdy), .DDRAM_WE(dwe), .DDRAM_RD(drd));

wire clk = emu.clk_sys;
int unsigned wrong = 0;
task automatic fail(input string s); wrong++; if (wrong < 12) $display("FAIL %s at %0t", s, $time); if ($test$plusargs("stop")) begin $display("FAIL: stopped"); $finish; end endtask
`include "tb/de25/emu_link.svh"

// ---- the DDR: the turned picture's three buffers at 0x24000000, one savestate at 0x3E000000
reg [31:0] fb [0:(3<<21)-1]; reg [63:0] st [0:(1<<19)-1];
wire [22:0] dk = {dad[21:0], 1'b0};
int unsigned rwait = 0, wbusy = 0, reads = 0, ndd = 0, nst = 0; reg rpend = 0; reg [28:0] rad;
reg go = 0;
always @(posedge dclk) begin
	drdy <= 0;
	if (wbusy != 0) wbusy = wbusy - 1;
	if (rpend) begin
		rwait = rwait - 1;
		if (rwait == 0) begin rpend = 0; drdy <= 1; reads <= reads + 1; ddo <= st[rad[18:0]]; end
	end else if (drd && !dbusy) begin rpend = 1; rwait = RL; rad = dad; if (dbc != 1 || dad[28:19] != 10'h0F8) fail("a DDR read"); end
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
`define M emu.m72
`define K `M.kna70h015
longint unsigned sig = 64'hcbf29ce484222325, asig = 64'hcbf29ce484222325, vsig = 64'hcbf29ce484222325, psig = 0;
int unsigned runclk = 0, fr = 0, pix = 0, lit = 0, loud = 0, cpuwr = 0, ymwr = 0, irqs = 0, pauses = 0;
reg vs_q = 0, ym_q = 0, ia_q = 0, pa_q = 0; reg [15:0] al_q = 0;
wire [127:0] now = {`M.cpu_mem_addr, `M.cpu_dout, `M.cpu_be, `M.MRD, `M.MWR, `M.IORD, `M.IOWR, `M.int_ack, `M.ce_cpu, `M.paused, `M.sound.z80_addr, `M.sound.z80_dout, `M.sound.z80_WR_n, `M.sound.z80_RD_n,
	`M.sound.z80_IORQ_n, `M.sound.SIRQ_N, `M.sound.CE_AUDIO, `M.sdr_bg_req, `M.sdr_sprite_req, `M.sdr_cpu_req};
always @(posedge clk) if (go) begin
	runclk <= runclk + 1;
	sig  <= (sig ^ now[63:0] ^ {now[126:64], 1'b0}) * 64'h100000001b3 + (sig >> 47);
	asig <= (asig ^ {32'd0, al, ar}) * 64'h100000001b3 + (asig >> 47);
	vsig <= (vsig ^ {36'd0, r, g, b, hs, vs, de, cep}) * 64'h100000001b3 + (vsig >> 47);
	al_q <= al; if (al != al_q) loud <= loud + 1;
	if (`M.MWR && `M.ce_cpu) cpuwr <= cpuwr + 1;
	ym_q <= `M.sound.SCS && !`M.sound.SWR_N; if (`M.sound.SCS && !`M.sound.SWR_N && !ym_q) ymwr <= ymwr + 1;
	ia_q <= `M.int_ack; if (`M.int_ack && !ia_q) irqs <= irqs + 1;
	pa_q <= `M.paused; if (`M.paused && !pa_q) pauses <= pauses + 1;
	if (runclk % SP == 0) $display("SIG %0d %h %h %h", runclk, sig, asig, vsig);
	if (runclk >= DB && runclk < DB + 2000) $display("DB %0d %h %h %b %h %b", runclk, now, al, {r != 0, hs, vs, de, cep}, `K.h_count, {emu.reset});
end
// the sprite engine's reads in the last whole frame
int unsigned sprn = 0, sprl = 0; reg spq = 0;
always @(posedge emu.CLK_96M) begin spq <= emu.sdr_sprite_req; if (emu.sdr_sprite_req && !spq) sprn = sprn + 1; end
always @(fr) begin sprl = sprn; sprn = 0; end
longint t_vs = 0, per = 0; reg fbd = 0;
always @(posedge vclk) if (go && cep) begin
	vs_q <= vs;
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
`ifdef MISTER_DE25
function automatic [15:0] ram(input int a); ram = {`M.work_ram.lane[1].ram.mem[a >> 1], `M.work_ram.lane[0].ram.mem[a >> 1]}; endfunction
`else
function automatic [15:0] ram(input int a); ram = `M.work_ram.ram[a >> 1]; endfunction
`endif

// the sound chip's enable, counted over 1 ms: 3.579545 MHz at every rate
task automatic sound(output int hz); longint t; int n; n = 0; t = $time;
	while ($time - t < 64'd1000000000) begin @(posedge clk); if (`M.sound.CE_AUDIO) n++; end hz = n * 1000; endtask
// one rate in the running machine: the frame's length and the sound's pitch
int unsigned nominal [0:3] = '{18176000, 20000000, 17544800, 16667000};       // ns: 55, 50 (its own count of lines), 57, 60 Hz; checked to 1 %
task automatic turn(input int s); int f0, hz, w0; longint want;
	w0 = ram('h18);
	if (`M.video_timing == 2'd1) wait (`K.v_count == 9'h5C);                  // a line that no other rate has
	status(OPT | (128'(s) << 8)); f0 = fr;
	while (fr < f0 + 3) begin @(posedge clk); end
	sound(hz);
	$display("RATE %0d: a frame %0d ns, the sound chip's clock %0d Hz", s, per / 1000, hz);
	if (hz < 3569000 || hz > 3590000) fail("the sound's pitch");
	want = nominal[s]; if (per / 1000 > want * 101 / 100 || per / 1000 < want * 99 / 100) fail("the frame's length");
	if (`M.paused) fail("the machine still stands");
	if (16'(ram('h18) - w0) < 2) fail("the program stands still");
endtask

int unsigned step = 0, ssn = 0, quiet = 0;
initial begin int size; reg [7:0] img [0:16383]; int hz;
	void'($value$plusargs("frames=%d", FRAMES)); void'($value$plusargs("st=%h", OPT)); void'($value$plusargs("rate=%d", RATE)); void'($value$plusargs("bad=%d", BAD));
	void'($value$plusargs("sp=%d", SP)); void'($value$plusargs("db=%d", DB)); void'($value$plusargs("rl=%d", RL)); void'($value$plusargs("wg=%d", WG)); TURN = $test$plusargs("turn"); SS = $test$plusargs("ss");
	$readmemh("rom.hex", img); size = 9745; if (BAD != 0) img[BAD] = ~img[BAD];
	#1; for (int i = 0; i < (1<<24); i++) chip.mem[i] = mix(i);               // tiles and sprites; the program comes by the player
	for (int i = 0; i < 8192; i++) chip.mem[i] = 16'hCCCC;
	chip.mem['h3FFF0 >> 1] = 16'h00EA; chip.mem['h3FFF2 >> 1] = 16'h0004; chip.mem['h3FFF4 >> 1] = 16'hCC00;      // JMP 0000:0400
	`K.v_count = 9'h80;                                                       // the counter's first pass, from 0, holds lines no later frame has: a pause there never ends
	repeat (30000) @(posedge clk);
	status(128'd1 | OPT | (128'(RATE) << 8));                                 // Main holds the core in reset while it loads
	if (emu.status[0] !== 1'b1) fail("the status words");
	for (int i = 0; i < 8; i++) file[i] = 8'(i * 29 + 5); load(16'd254, 8, 0);
	for (int i = 0; i < size; i++) file[i] = img[i];
	load(16'd0, size, 0);
	repeat (40000) @(posedge clk);
	while (`M.paused) @(posedge clk);                                         // a change of rate pauses the machine for a frame
	repeat (200) @(posedge clk);
	// both texts leave the reset with the same counters: they came here by different ways
	@(negedge clk);
	`M.ce_steady_div = 0; `M.ce_steady_count = 0; `M.ce_cpu_count = 0; `M.ce_cpu = 0; `M.ce_filter_counter = 0;
	`M.pixel_cen.cencnt = 0; `M.pixel_cen.half = 0; `M.pixel_cen.edgecnt = 0; `M.sound.jt51_cen.cencnt = 0; `M.sound.jt51_cen.half = 0; `M.sound.jt51_cen.edgecnt = 0;
	`K.h_count = 10'h100; `K.v_count = 9'h72; `K.int_d_latch = 0;
	`define Y emu.jtframe_resync                                                // it remembers the last two frames' sync
	for (int i = 0; i < 2; i++) begin `Y.hs_pos[i] = 0; `Y.vs_hpos[i] = 0; `Y.vs_vpos[i] = 0; `Y.hs_len[i] = 0; `Y.vs_len[i] = 0; end
	`Y.hs_cnt = 0; `Y.vs_cnt = 0; `Y.hs_hold = 0; `Y.vs_hold = 0; `Y.field = 0; `Y.hs_out = 0; `Y.vs_out = 0;
`ifdef SDR25
	`SDR25.refresh_count = 0;                                                 // the refreshes too, but in the "own" arm
`endif
	repeat (1400000) @(posedge clk);                                          // two frames: the sync stage learns the raster
	vs_q = vs;
	status(OPT | (128'(RATE) << 8));
	wait (emu.reset === 1'b0); @(posedge clk); go = 1;
	while (fr < FRAMES || (SS && ssn != 3 && step < 250)) begin
		repeat (40000) @(posedge clk);
		step++;
		pad(step[0], {$urandom} & 32'h000000FF);
		if (SS && !`M.paused) quiet++; else quiet = 0;
		if (SS && ssn == 0 && step == 50) begin status(OPT | (128'd1 << 43)); status(OPT); ssn = 1; quiet = 0; end         // save
		if (SS && ssn == 1 && nst > 10000 && quiet == 2) begin
			status(OPT | (128'd1 << 44)); status(OPT); ssn = 2; quiet = 0; end                                        // restore, once the save has ended
		if (ssn == 2 && quiet == 20) ssn = 3;
	end
	if (SS && ssn != 3) fail("the savestate");
	if (TURN) begin turn(3); turn(2); turn(1); turn(3); turn(0); end
	else begin sound(hz); $display("RATE %0d: a frame %0d ns, the sound chip's clock %0d Hz", RATE, per / 1000, hz); end
	if (BAD == 0) begin
		if (cpuwr < 1000) fail("the main CPU does not run");
		if (irqs < 2) fail("no interrupts");
		if (sprl == 0) fail("the sprite engine has stopped");
		if (ymwr < 100) fail("the sound CPU does not run");
		if (lit < 100000) fail("the picture is empty");
		if (loud < 1000) fail("no sound");
		if (OPT[10] && ndd < 10000) fail("no turned picture");
		if (ram('h18) < 5) fail("the program's loop");
		if (ram('h10) != 0) fail($sformatf("the program read %0d wrong words", ram('h10)));
		for (int i = 0; i < 'h2000; i++) if (chip.mem[i/2][8*(i%2) +: 8] !== img[5 + i]) begin fail("the program in the SDRAM"); break; end
	end
	if (chip.errors != 0) fail("the SDRAM's limits");
	$display("END %0d clocks, %0d frames, %0d loops, %0d interrupts, %0d CPU writes, %0d sound chip writes, %0d pauses, %0d DDR writes, %0d savestate words, %0d SDRAM reads", runclk, ram('h0), ram('h18), irqs, cpuwr, ymwr, pauses, ndd, nst, chip.reads);
	$display("%s: irem_emu", wrong == 0 ? "PASS" : "FAIL");
	$finish;
end
endmodule
