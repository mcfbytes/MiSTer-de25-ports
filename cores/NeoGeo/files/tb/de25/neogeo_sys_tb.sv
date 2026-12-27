// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core (neogeo.sv with the real FX68K, T80, LSPC, YM2610) on models of its SDRAM and DDR, loaded as Main
// loads it, running neogeo_sys_prog.py's program. Two builds are compared: the DE25 text at this board's DDR latency,
// and upstream's text (NG_UPSTREAM) with DDR fast enough that no CPU waits. Every bus cycle of both CPUs, with its
// clock number, every pixel and every audio sample must be the same (tb/de25/neogeo_sys.sh).
`timescale 1ns/1ns
module tb;

reg c96 = 0, c48 = 0, c50 = 0;
always begin #5 c96 = 1; c48 = ~c48; #5 c96 = 0; end
always #10 c50 = ~c50;

// ---- Main's side (neogeo_hps_io_stub.sv) ----
reg  [63:0] status = 0;
reg         io_wr = 0, io_dl = 0;
reg  [26:0] io_addr = 0;
reg  [15:0] io_dout = 0;
reg   [7:0] io_idx = 0;
wire        io_wait;
reg  [15:0] joy = 0;

integer lat = 44, frames = 3, phase = 0, hiccup = 1, mvs = 0, cd = 0, pcm = 0, save = 0;
reg sv_mount = 0, sv_load = 1;               // the save file: mounted during the load, read by the core, saved in frame 2
reg [31:0] cfg = 0;                          // the cartridge's chips and waits (neogeo.sv, cfg)
string  dir = ".", tag = "x";

// ---- the core ----
wire [12:0] SA; wire [1:0] SBA; wire nCS, nRAS, nCAS, nWE, DQML, DQMH;
tri  [15:0] SDQ;
wire [15:0] q0, q1; wire oe0, oe1;
wire  [7:0] BURSTCNT, BE; wire [28:0] DADDR; wire [63:0] DDOUT, DDIN; wire DBUSY, DREADY, DRD, DWE, DCLK;
wire [15:0] AL, AR; wire [7:0] VR, VG, VB; wire VHS, VVS, VDE, CE;
wire [383:0] HPS_BUS;
wire [3:0] ADC_BUS;

emu emu
(
	.CLK_50M(c50), .RESET(1'b0), .HPS_BUS(HPS_BUS),
`ifndef NG_UPSTREAM
	.PLL_REFCLK(c50), .PLL_REFRST(1'b0), .PLL_UPCLK(c50), .PLL_UPLOCKED(1'b1),
`endif
	.CLK_VIDEO(), .CE_PIXEL(CE), .VIDEO_ARX(), .VIDEO_ARY(), .VGA_R(VR), .VGA_G(VG), .VGA_B(VB), .VGA_HS(VHS), .VGA_VS(VVS),
	.VGA_DE(VDE), .VGA_F1(), .VGA_SL(), .VGA_SCALER(), .VGA_DISABLE(), .HDMI_WIDTH(12'd1280), .HDMI_HEIGHT(12'd720),
	.HDMI_FREEZE(), .HDMI_BLACKOUT(), .HDMI_BOB_DEINT(),
	.LFB_FMT(), .LFB_BASE(), .LFB_WIDTH(), .LFB_HEIGHT(), .LFB_STRIDE(),
	.LED_USER(), .LED_POWER(), .LED_DISK(), .BUTTONS(), .CLK_AUDIO(1'b0), .AUDIO_L(AL), .AUDIO_R(AR), .AUDIO_S(), .AUDIO_MIX(),
	.ADC_BUS(ADC_BUS), .SD_SCK(), .SD_MOSI(), .SD_MISO(1'b0), .SD_CS(), .SD_CD(1'b0),
	.DDRAM_CLK(DCLK), .DDRAM_BUSY(DBUSY), .DDRAM_BURSTCNT(BURSTCNT), .DDRAM_ADDR(DADDR), .DDRAM_DOUT(DDOUT),
	.DDRAM_DOUT_READY(DREADY), .DDRAM_RD(DRD), .DDRAM_DIN(DDIN), .DDRAM_BE(BE), .DDRAM_WE(DWE),
	.SDRAM_CLK(), .SDRAM_CKE(), .SDRAM_A(SA), .SDRAM_BA(SBA), .SDRAM_DQ(SDQ), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH),
	.SDRAM_nCS(nCS), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nWE(nWE),
	.UART_CTS(1'b0), .UART_RTS(), .UART_RXD(1'b0), .UART_TXD(), .UART_DTR(), .UART_DSR(1'b0), .USER_IN(7'h7F), .USER_OUT(),
	.OSD_STATUS(1'b0)
);

neogeo_chip #(.CHIP(0)) C0(.clk(c96), .cs_n(nCS),  .ras_n(nRAS), .cas_n(nCAS), .we_n(nWE), .ba(SBA), .a(SA), .dqm({DQMH, DQML}), .d(SDQ), .q(q0), .oe(oe0));
neogeo_chip #(.CHIP(1)) C1(.clk(c96), .cs_n(~nCS), .ras_n(nRAS), .cas_n(nCAS), .we_n(nWE), .ba(SBA), .a(SA), .dqm({DQMH, DQML}), .d(SDQ), .q(q1), .oe(oe1));
assign SDQ = oe0 ? q0 : oe1 ? q1 : 16'hzzzz;
neogeo_ddr DDR(.clk(c96), .latency(lat), .hiccup(hiccup[0]), .DDRAM_CLK(DCLK), .DDRAM_BUSY(DBUSY), .DDRAM_BURSTCNT(BURSTCNT),
	.DDRAM_ADDR(DADDR), .DDRAM_DOUT(DDOUT), .DDRAM_DOUT_READY(DREADY), .DDRAM_RD(DRD), .DDRAM_DIN(DDIN), .DDRAM_BE(BE), .DDRAM_WE(DWE));

// ---- load, as neogeo_loader.cpp: images in DDR, then index 10 words {index, size lo, size hi, copy flag, 0} ----
reg [15:0] img [0:(1<<20)-1];
task automatic stage(input string f, input [31:0] at, input integer words);     // at: byte offset from 0x30000000
	integer i;
	for (i = 0; i < words; i = i + 1) img[i] = 0;
	$readmemh({dir, "/", f, ".hex"}, img);
	for (i = 0; i < words; i = i + 1) DDR.mem[(at >> 3) + (i >> 2)][(i & 3) * 16 +: 16] = img[i];
endtask
task word(input [26:0] a, input [15:0] d);
	while (io_wait) @(posedge c48);
	io_addr <= a; io_dout <= d; io_wr <= 1; @(posedge c48); io_wr <= 0; repeat (6) @(posedge c48);
	while (io_wait) @(posedge c48);
endtask
task ctl(input [15:0] w0, input [31:0] w1, input [15:0] w3);
	io_idx <= 8'd10; repeat (4) @(posedge c48); io_dl <= 1; repeat (4) @(posedge c48);
	word(0, w0); word(2, w1[15:0]); word(4, w1[31:16]); word(6, w3); word(8, 0);
	io_dl <= 0; repeat (4) @(posedge c48);
endtask

wire nRES = emu.nRESET;
integer ck = 0, fr = -1, ft, i;
reg go = 0;
always @(posedge c48) ck <= ck + 1;

initial begin
	void'($value$plusargs("lat=%d", lat));       void'($value$plusargs("frames=%d", frames));
	void'($value$plusargs("phase=%d", phase));   void'($value$plusargs("hiccup=%d", hiccup));
	void'($value$plusargs("mvs=%d", mvs));       void'($value$plusargs("cd=%d", cd));
	void'($value$plusargs("cfg=%h", cfg));       void'($value$plusargs("joy=%h", joy));
	void'($value$plusargs("pcm=%d", pcm));       void'($value$plusargs("save=%d", save));
	void'($value$plusargs("dir=%s", dir));
	void'($value$plusargs("tag=%s", tag));
	ft = $fopen({dir, "/", tag, ".trace"}, "w");
	status = 0; status[1] = mvs[0];
	repeat (200) @(posedge c48);
	status[0] <= 1;
	repeat (30000) @(posedge c48);               // the SDRAM's start-up
	ctl(16'h8000, cd != 0 ? 32'h8000_0000 : cfg, 0);    // the configuration word: a cartridge, or a CD system
	stage("sp", 32'h0800_0000, 1 << 16);  ctl(16'h0000, 32'h2_0000, 1);
	if (cd == 0) begin
		stage("m1", 32'h0200_0000, 1 << 16);  ctl(16'h0009, 32'h2_0000, 0);
		stage("v",  32'h0000_0000, 1 << 17);  ctl(16'h0010, 32'h4_0000, 0);
		stage("v",  32'h0100_0000, 1 << 17);  ctl(16'h0030, 32'h4_0000, 0);
		stage("s1", 32'h0800_0000, 1 << 16);  ctl(16'h0008, 32'h2_0000, 1);
		stage("p",  32'h0800_0000, 1 << 20);  ctl(16'h0004, 32'h20_0000, 1);
		stage("c",  32'h0800_0000, 1 << 18);  ctl(16'h000F, 32'h8_0000, 1);
	end
	if (pcm != 0) stage("v", 32'h0100_0000, 1 << 17);   // a CD's PCM RAM, already filled
	$display("loaded at clock %0d; M1 mask %h, C start %0d", ck, emu.MROM_MASK, emu.CROM_START);
	while (ck < 2400000) @(posedge c48);         // the same clock in both builds
	if (phase != 0) begin                        // a short run first moves the Z80's divider against the 68000's
		status[0] <= 0; repeat (80000 + 2 * phase) @(posedge c48); status[14] <= 1; repeat (2000) @(posedge c48);
		while (ck < 2700000) @(posedge c48);
	end
	if (save != 0) begin sv_mount <= 1; @(posedge c48); sv_mount <= 0; repeat (4) @(posedge c48); end
	status[0] <= 0; status[14] <= 0;
	go <= 1;
end

// ---- traces ----
integer n68 = 0, nz = 0, w68 = 0, wz = 0, npix = 0, nstop = 0, nstopc = 0;
integer t0 = 0;
integer rf0 = 0, rf1 = 0, rt0 = 0, rt1 = 0;      // the SDRAM's refreshes over whole frames
reg nas_d = 1, zrd_d = 1, zwr_d = 1, vvs_d = 0, res_d = 0, en_d = 1;
reg [23:0] sig_v = 0, sig_r = 0; reg [15:0] sig_p = 0, sig_d = 0; reg [31:0] sig_a = 0;
`define HASH(s, d) s <= {s[$bits(s)-2:0], s[$bits(s)-1] ^ s[6]} ^ {d};
wire dtack_raw = emu.nDTACK;                     // NEO-C1's own answer, without the memory's
wire rom_zone = ~&{emu.nSROMOE, emu.nROMOE, emu.nPORTOE};
always @(posedge c48) if (go) begin
	res_d <= nRES;
	if (nRES & ~res_d) begin t0 <= ck; $fwrite(ft, "R %0d\n", ck); end
	if (nRES) begin
		nas_d <= emu.nAS; zrd_d <= emu.Z80_nSDRD | emu.Z80_nMREQ; zwr_d <= emu.Z80_nSDWR; en_d <= emu.adpcm_en;
		// a 68000 cycle, at the end of its strobe
		if (emu.nAS & ~nas_d) begin
			n68 <= n68 + 1;
			$fwrite(ft, "M %0d %h %b %h\n", ck - t0, {adr_q, 1'b0}, rw_q, dat_q);
		end
		if (emu.CLK_EN_68K_N & ~emu.nAS & rom_zone & ~dtack_raw & emu.nDTACK_ADJ) w68 <= w68 + 1;
		if ((emu.Z80_nSDRD | emu.Z80_nMREQ) & ~zrd_d) begin nz <= nz + 1; $fwrite(ft, "Z %0d %h %h\n", ck - t0, za_q, zd_q); end
		if (emu.Z80_nSDWR & ~zwr_d) $fwrite(ft, "W %0d %h %h\n", ck - t0, za_q, zo_q);
		if (emu.CLK_EN_4M_N & ~emu.Z80_nWAIT & (&zrdcnt)) wz <= wz + 1;
		if (en_d & ~emu.adpcm_en) nstop <= nstop + 1;
		if (~emu.adpcm_en) nstopc <= nstopc + 1;
		if (CE & VDE) begin `HASH(sig_v, {VR, VG, VB}) npix <= npix + 1; end
		if (emu.CLK_EN_6MB) begin `HASH(sig_p, emu.PAL_RAM_ADDR) `HASH(sig_d, emu.PAL_RAM_DATA) end
		if (emu.ce_pix) begin `HASH(sig_r, {emu.r, emu.g, emu.b}) end
		if (emu.CLK_EN_1HB) `HASH(sig_a, {AL, AR});
		vvs_d <= VVS;
		if (VVS & ~vvs_d) begin
			fr <= fr + 1;
			$fwrite(ft, "F %0d video %h pixels %0d (palette address %h data %h, cleaned %h) audio %h\n", ck - t0, sig_v, npix, sig_p, sig_d, sig_r, sig_a);
			if (fr == -1) begin rf0 <= C0.n_ref; rt0 <= ck; end
			rf1 <= C0.n_ref; rt1 <= ck;
			if (save != 0 && fr == 1) begin sv_load <= 0; status[12] <= 1; end
			if (fr + 1 == frames) finish_up;
		end
	end
end
reg [23:1] adr_q; reg rw_q; reg [15:0] dat_q; reg [15:0] za_q; reg [7:0] zd_q, zo_q; reg [3:0] zrdcnt = 0;
always @(posedge c48) begin
	if (~emu.nAS) begin adr_q <= emu.M68K_ADDR; rw_q <= emu.M68K_RW; dat_q <= emu.M68K_RW ? emu.FX68K_DATAIN : emu.FX68K_DATAOUT; end
	za_q <= emu.Z80_SDA; zd_q <= emu.SDD_IN; zo_q <= emu.Z80_SDD_OUT;
	// WAIT counts from T2's enable on: 11 clocks after RD falls
	zrdcnt <= (emu.Z80_nSDRD | emu.Z80_nMREQ) ? 4'd0 : &zrdcnt ? zrdcnt : (zrdcnt + 1 >= 10) ? 4'd15 : zrdcnt + 1'd1;
end

`ifndef NG_UPSTREAM
// the M1 line: clocks of 96 MHz from the Z80's new address to its answer, and what the SDRAM did in a late one
integer za = 0, zmax = 0, zlate = 0, zhist [0:9];
reg [40*8-1:0] zlog = 0; reg [7:0] zc;
initial for (int k = 0; k < 10; k++) zhist[k] = 0;
always @(posedge c96) if (go & nRES) begin
	zc = emu.SDRAM_MUX.Z_RUN ? "z" : emu.SDRAM_MUX.CROM_RD_RUN ? "c" : emu.SDRAM_MUX.SFIX_RD_RUN ? "s" : emu.SDRAM_MUX.M68K_RD_RUN ? "m" : (emu.ram1.state != 5) ? "r" : ".";
	zlog <= {zlog[39*8-1:0], emu.M1ROM.z_gate && zc == "." ? "g" : zc};
	if (emu.M1ROM.look & ~emu.M1ROM.hit & ~emu.M1ROM.busy) za <= 0; else za <= za + 1;
	if (emu.M1ROM.busy && emu.SDRAM_MUX.Z_RUN && emu.sdram_ready && ~emu.SDRAM_MUX.SDRAM_RD) begin
		if (za > zmax) zmax <= za;
		zhist[za / 4 > 9 ? 9 : za / 4]++;
		if (za > 34) begin zlate++; if (zlate < 20) $display("late M1 line, %0d clocks: %s (%0d:%0d)", za, zlog, emu.LSPC.PIXELC, emu.RFSH); end
	end
end
// more than one driver on the 68000's bus, or a read nobody answers
integer ov = 0, op = 0;
wire [7:0] drv = {emu.DRV_PROM, |{emu.XRAM_CS & ~emu.nPORTOE, emu.DRV_SYNC}, ~emu.nWRL | ~emu.nWRU,
	(~emu.nSRAMOEL | ~emu.nSRAMOEU) & emu.SYSTEM_MVS, ~(emu.nCRDC & emu.nPAL) & emu.M68K_RW, ~emu.nLSPOE,
	~emu.nDIPRD0 | ~emu.nDIPRD1, ~emu.C1.nCTRL1_ZONE | ~emu.C1.nCTRL2_ZONE | ~emu.C1.nSTATUSB_ZONE | (emu.M68K_RW & ~emu.C1.nICOM_ZONE)};
always @(posedge c48) if (nRES & ~emu.nAS & emu.M68K_RW & emu.CLK_EN_68K_N) begin
	if ($countones(drv[7:3]) + (|drv[2:0]) > 1) ov <= ov + 1;
	if (drv == 0 && emu.FC1 != emu.FC0) op <= op + 1;
end
`endif

// the samples' reads of DDR, and the loudest output
integer nddr = 0; reg [15:0] peak = 0;
always @(posedge DCLK) if (go & nRES & DRD & ~DBUSY) nddr <= nddr + 1;
always @(posedge c48) if (go & nRES) peak <= peak | (AL ^ {16{AL[15]}});

task finish_up;
	$fwrite(ft, "E 68000 %0d Z80 %0d\n", n68, nz);
	$fclose(ft);
	$display("%s: %0d frames, 68000 cycles %0d (ROM waits past NEO-C1's %0d), Z80 reads %0d (WAIT samples low %0d), YM2610 stops %0d (clocks of 48 MHz %0d)",
		tag, fr + 1, n68, w68, nz, wz, nstop, nstopc);
	$display("%s: SDRAM errors chip 0 %0d (tRP %0d tRFC %0d tRAS %0d tRC %0d tRCD %0d bank %0d ref %0d mode %0d), chip 1 %0d; refreshes %0d; DDR range %0d",
		tag, C0.errs, C0.e_rp, C0.e_rfc, C0.e_ras, C0.e_rc, C0.e_rcd, C0.e_bank, C0.e_ref, C0.e_mode, C1.errs, C0.n_ref, DDR.bad);
`ifndef NG_UPSTREAM
	$display("%s: bus reads with two drivers %0d, with none %0d; late data stopped the YM2610 %0d times", tag, ov, op, nstop);
	$display("%s: M1 line, clocks of 96 MHz from the request: at most %0d; by fours: %p", tag, zmax, zhist);
`endif
	$display("%s: %0d refreshes a chip in 64 ms, by %0d whole frames", tag, (C0.n_ref - rf0) * 64 / ((ck - rt0) / 48000), fr);
	if (save != 0) $display("%s: save file, blocks read %0d, written %0d", tag, emu.hps_io.nld, emu.hps_io.nsv);
	$display("%s: DDR reads for the samples %0d, sound peak bits %h", tag, nddr, peak);
	$finish;
endtask
initial begin #400000000; $display("%s: TIMEOUT", tag); $finish; end

endmodule

`ifndef NG_UPSTREAM
// the clocks come from the bench: both of de25/rtl/pll.sv's families are the same here (the switch has its own bench)
module pll
(
	input wire refclk, permit_cal, refclk_mvs, rst_mvs, clk_fab, rst, mvs, parked, ddr_idle,
	output wire quiesce, outclk_0, outclk_1, outclk_2, locked, output wire [7:0] status
);
assign quiesce = 0, outclk_0 = tb.c96, outclk_1 = tb.c48, outclk_2 = tb.c96, locked = 1, status = 0;
endmodule
`else
module pll(input refclk, rst, output outclk_0, outclk_1, input [63:0] reconfig_to_pll, output [63:0] reconfig_from_pll, output locked);
assign outclk_0 = tb.c96, outclk_1 = tb.c48, locked = 1, reconfig_from_pll = 0;
endmodule
module pll_cfg(input mgmt_clk, mgmt_reset, mgmt_read, mgmt_write, input [5:0] mgmt_address, input [31:0] mgmt_writedata,
	output [31:0] mgmt_readdata, output mgmt_waitrequest, output [63:0] reconfig_to_pll, input [63:0] reconfig_from_pll);
assign mgmt_waitrequest = 0, mgmt_readdata = 0, reconfig_to_pll = 0;
endmodule
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="", oe_reg="", power_up_high="", width=1)
	(input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = ~outclock;
endmodule
`endif
