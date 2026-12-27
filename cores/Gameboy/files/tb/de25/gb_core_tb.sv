// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core (Gameboy.sv, `emu`) under MISTER_DE25 with an SDRAM chip, a DDR stand-in and a host stand-in in place of
// hps_io: it loads a cartridge and a save file, then writes what the machine did (CPU and DMA writes with their CPU
// tick, sound, frames) to a log. gb_core.sh compares the logs of different SDRAM timings and speeds.
`timescale 1ps/1ps

module hps_io #(parameter CONF_STR = "", WIDE = 0, VDNUM = 1) (
	input clk_sys, inout [383:0] HPS_BUS, inout [35:0] EXT_BUS,
	output reg ioctl_download, output reg ioctl_wr, output reg [26:0] ioctl_addr, output reg [15:0] ioctl_dout,
	input ioctl_wait, output reg [15:0] ioctl_index,
	input [31:0] sd_lba[VDNUM], input [VDNUM-1:0] sd_rd, input [VDNUM-1:0] sd_wr, output reg [VDNUM-1:0] sd_ack,
	output reg [7:0] sd_buff_addr, output reg [15:0] sd_buff_dout, input [15:0] sd_buff_din[VDNUM], output reg sd_buff_wr,
	output reg [VDNUM-1:0] img_mounted, output reg img_readonly, output reg [63:0] img_size,
	output [1:0] buttons, output reg [127:0] status, input [15:0] status_menumask, input [127:0] status_in, input status_set,
	output direct_video, inout [21:0] gamma_bus, output forced_scandoubler,
	output [31:0] joystick_0, output [31:0] joystick_1, output [31:0] joystick_2, output [31:0] joystick_3,
	output [15:0] joystick_l_analog_0, input [15:0] joystick_0_rumble, output [10:0] ps2_key, output [24:0] ps2_mouse,
	input info_req, input [7:0] info, output [64:0] RTC, output [32:0] TIMESTAMP);
assign {buttons, direct_video, forced_scandoubler, joystick_0, joystick_1, joystick_2, joystick_3} = '0;
assign {joystick_l_analog_0, ps2_key, ps2_mouse, RTC, TIMESTAMP} = '0;
assign gamma_bus[20:0] = '0;

reg [15:0] rom [0:65535];
reg [15:0] sav [0:4095];
integer    i, lba, got = 0, bad = 0;
reg        ready = 0;
initial begin
	{ioctl_download, ioctl_wr, ioctl_addr, ioctl_dout, ioctl_index, sd_ack, sd_buff_addr, sd_buff_dout, sd_buff_wr} = '0;
	{img_mounted, img_readonly, img_size} = '0;
	status = 0; status[42] = 1;   // fast boot
	for (i = 0; i < 4096; i = i + 1) sav[i] = 16'(i * 40503) ^ 16'(i >> 3);
	@(posedge ready);
	repeat (40) @(posedge clk_sys);
	ioctl_index <= 1; ioctl_download <= 1;
	repeat (8) @(posedge clk_sys);
	img_mounted <= 1; img_size <= 8192; @(posedge clk_sys) img_mounted <= 0;
	for (i = 0; i < 1024; i = i + 1) begin   // the header and the program; the rest is in the chip already
		ioctl_addr <= 27'(2 * i); ioctl_dout <= rom[i]; ioctl_wr <= 1;
		@(posedge clk_sys) ioctl_wr <= 0;
		repeat (31) @(posedge clk_sys);
		while (ioctl_wait) @(posedge clk_sys);
	end
	ioctl_download <= 0;
end
// one 512-byte block per request. Words to the core come at a fixed pace, so the machine starts at the same clock whatever
// the SDRAM's timing; words from it as soon as it lets go of its wait
always begin
	@(posedge clk_sys);
	if (sd_rd[0] | sd_wr[0]) begin : blk
		reg wr; integer w;
		wr = sd_wr[0]; lba = sd_lba[0];
		sd_ack <= 1; sd_buff_addr <= 0;
		for (w = 0; w < 256; w = w + 1) begin
			sd_buff_addr <= 8'(w);
			if (!wr) begin sd_buff_dout <= sav[lba * 256 + w]; repeat (2) @(posedge clk_sys); sd_buff_wr <= 1; @(posedge clk_sys) sd_buff_wr <= 0; repeat (28) @(posedge clk_sys); end
			repeat (3) @(posedge clk_sys);
			while (ioctl_wait) @(posedge clk_sys);
			// the test program writes the first 32 bytes only: the rest must come back as they were loaded
			if (wr && lba * 256 + w >= 16) begin
				got = got + 1;
				if (sd_buff_din[0] !== sav[lba * 256 + w]) begin bad = bad + 1; if (bad < 4) $display("save word %0d: %h, was %h", lba * 256 + w, sd_buff_din[0], sav[lba * 256 + w]); end
			end
		end
		repeat (2) @(posedge clk_sys);
		sd_ack <= 0;
		repeat (4) @(posedge clk_sys);
	end
end
endmodule

module gb_core_tb;
reg clk50 = 0;
always #10000 clk50 = ~clk50;
reg up_locked = 0;
initial #200000 up_locked = 1;

wire CLK_VIDEO, CE_PIXEL, VGA_HS, VGA_VS, VGA_DE;
wire [7:0] VGA_R, VGA_G, VGA_B;
wire [15:0] AUDIO_L, AUDIO_R;
wire DCLK, DRD, DWE; wire [28:0] DADDR; wire [63:0] DDIN; wire [7:0] DBE, DBC;
reg [63:0] DDOUT = 0; reg DRDY = 0;
wire SCLK, DQML, DQMH, nCS, nCAS, nRAS, nWE; wire [12:0] SA; wire [1:0] SBA; wire [15:0] SDQ;
wire [383:0] HPS_BUS; wire [3:0] ADC_BUS;
emu emu(.CLK_50M(clk50), .PLL_REFCLK(clk50), .PLL_REFRST(1'b0), .PLL_UPCLK(clk50), .PLL_UPLOCKED(up_locked), .RESET(1'b0),
	.HPS_BUS(HPS_BUS), .CLK_VIDEO(CLK_VIDEO), .CE_PIXEL(CE_PIXEL), .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B),
	.VGA_HS(VGA_HS), .VGA_VS(VGA_VS), .VGA_DE(VGA_DE), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080),
	.LFB_FMT('0), .LFB_BASE('0), .LFB_WIDTH('0), .LFB_HEIGHT('0), .LFB_STRIDE('0),
	.CLK_AUDIO(1'b0), .AUDIO_L(AUDIO_L), .AUDIO_R(AUDIO_R), .ADC_BUS(ADC_BUS), .SD_MISO(1'b0), .SD_CD(1'b0),
	.DDRAM_CLK(DCLK), .DDRAM_BUSY(1'b0), .DDRAM_BURSTCNT(DBC), .DDRAM_ADDR(DADDR), .DDRAM_DOUT(DDOUT), .DDRAM_DOUT_READY(DRDY),
	.DDRAM_RD(DRD), .DDRAM_DIN(DDIN), .DDRAM_BE(DBE), .DDRAM_WE(DWE),
	.SDRAM_CLK(SCLK), .SDRAM_A(SA), .SDRAM_BA(SBA), .SDRAM_DQ(SDQ), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_nCS(nCS),
	.SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nWE(nWE),
	.UART_CTS(1'b0), .UART_RXD(1'b0), .UART_DSR(1'b0), .USER_IN(7'h7F), .OSD_STATUS(1'b0));

// ---- SDRAM: CL2, data valid 8 ns after the chip's clock edge; the strict rules are gb_sdram.sh's
reg [15:0] m0 [0:65535]; reg [15:0] m1 [0:65535];
reg [15:0] chip_rom [0:65535]; reg [12:0] row [0:3]; reg [15:0] p1, dq; reg v1 = 0, dv = 0;
assign SDQ = dv ? dq : 16'hZZZZ;
integer n_act = 0, n_ref = 0, n_other = 0;
wire [15:0] lin = {SA[2:0], row[SBA]};
always @(posedge SCLK) begin
	v1 <= 0; dv <= #8000 v1; dq <= #8000 p1;
	case ({nRAS, nCAS, nWE})
	3'b011: begin n_act = n_act + 1; row[SBA] <= SA; end
	3'b101: begin v1 <= 1; p1 <= SBA == 1 ? m1[lin] : m0[lin]; if (SBA[1]) n_other = n_other + 1; end
	3'b100: if (SBA == 1) begin if (!DQML) m1[lin][7:0] <= SDQ[7:0]; if (!DQMH) m1[lin][15:8] <= SDQ[15:8]; end
		else begin if (!DQML) m0[lin][7:0] <= SDQ[7:0]; if (!DQMH) m0[lin][15:8] <= SDQ[15:8]; end
	3'b001: n_ref = n_ref + 1;
	default: ;
	endcase
end

// ---- DDR: one word per request (rtl/ddram.sv), 40 clocks late
reg [63:0] ddr [0:131071]; reg [16:0] da; integer dl = 0, n_dw = 0, n_dr = 0;
always @(posedge DCLK) begin
	DRDY <= 0;
	if (DWE) begin n_dw = n_dw + 1; for (int b = 0; b < 8; b++) if (DBE[b]) ddr[DADDR[16:0]][8*b +: 8] <= DDIN[8*b +: 8]; end
	if (DRD) begin n_dr = n_dr + 1; da <= DADDR[16:0]; dl = 40; end
	else if (dl > 0) begin dl = dl - 1; if (dl == 0) begin DDOUT <= ddr[da]; DRDY <= 1; end end
end

// Gameboy_DE25.sdc gives the SDRAM's read data two clk_ram: they must change with the rising edge of clk_sys, never between two
integer n_off = 0; reg [31:0] rd_q = 0;
always @(negedge emu.clk_ram) begin
	if ({emu.sdo_raw, emu.save_dout} != rd_q && !emu.clk_sys) n_off = n_off + 1;
	rd_q <= {emu.sdo_raw, emu.save_dout};
end

// ---- the log
integer f, tick = 0, cyc = 0, afr = 0; reg wr_q = 0; reg [31:0] ah = 0, vh = 0; reg vs_q = 0; integer npix = 0, frames = 0, loops = 0;
reg [255:0] romf = 0, logf = 0;
integer ff = 0, sv = 0, ss = 0, us = 0, model = 0, extra = 0, nframes_nz = 0; reg run = 0, left = 0;
wire clk = emu.clk_sys;
always @(posedge clk) if (run) begin
	cyc = cyc + 1;
	if (emu.gb.ce_cpu) begin
		tick = tick + 1;
		ah = {ah[30:0], ah[31]} ^ {AUDIO_L, AUDIO_R};
		if (left && tick[13:0] == 0) $fdisplay(f, "%0d A %h", tick, ah);
	end
	wr_q <= !emu.gb.cpu_wr_n;
	if (!emu.gb.cpu_wr_n && !wr_q) begin
		if (emu.gb.cpu_addr == 16'hFF50 && !left) begin left = 1; tick = 0; ah = 0; end   // the boot ROM's last write: tick 0
		$fdisplay(f, "%0d W %h %h", tick, emu.gb.cpu_addr, emu.gb.cpu_do);
		if (emu.gb.cpu_addr == 16'hC000) loops = loops + 1;
	end
	if (emu.gb.vram_wren && emu.gb.ce_cpu && emu.gb.hdma_rd) $fdisplay(f, "%0d V %h %h", tick, emu.gb.vram_addr, emu.gb.vram_di);
end
always @(posedge CLK_VIDEO) if (run) begin
	if (CE_PIXEL && VGA_DE) begin vh = ({vh[30:0], vh[31]} ^ {8'd0, VGA_R, VGA_G, VGA_B}) + 32'd1; npix = npix + 1; end
	vs_q <= VGA_VS;
	if (VGA_VS && !vs_q) begin
		if (ff == 0) $fdisplay(f, "%0d F %h %0d", tick, vh, npix);
		frames = frames + 1; vh = 0; npix = 0;
	end
end

// +hb: a line on the console per simulated ms
integer hb = 0, ms = 0;
initial if ($value$plusargs("hb=%d", hb)) forever begin
	#1000000000 ms = ms + 1;
	$display("%0d ms: rst %b dl %b addr %h bk %b wait %b%b tick %0d pc %h lines act %0d ref %0d ff50 %b", ms, emu.reset, emu.cart_download, emu.ioctl_addr, emu.bk_state,
		emu.ioctl_wait, emu.save_wait, tick, emu.gb.cpu_addr, n_act, n_ref, emu.gb.boot_rom_enabled);
	$fflush;
end

initial begin
	void'($value$plusargs("ff=%d", ff)); void'($value$plusargs("sv=%d", sv)); void'($value$plusargs("ss=%d", ss));
	void'($value$plusargs("us=%d", us)); void'($value$plusargs("model=%d", model)); void'($value$plusargs("extra=%d", extra));
	void'($value$plusargs("rom=%s", romf)); void'($value$plusargs("log=%s", logf));
	f = $fopen(string'(logf), "w");
	$readmemh(string'(romf), emu.hps_io.rom);
	$readmemh(string'(romf), chip_rom);
	for (int a = 1024; a < 65536; a++) m0[a] = chip_rom[a];
	$readmemh("boot.hex", emu.gb.boot_rom.rom);
	// without +boot=1, a boot ROM of two instructions in every page: jp 00FE, ldh (50),a
	if (!$test$plusargs("boot")) for (int a = 0; a < 4096; a++) emu.gb.boot_rom.rom[a] = (a & 255) == 0 ? 8'h3E : (a & 255) == 1 ? 8'h11 : (a & 255) == 2 ? 8'hC3 :
		(a & 255) == 3 ? 8'hFE : (a & 255) == 4 ? 8'h00 : (a & 255) == 254 ? 8'hE0 : (a & 255) == 255 ? 8'h50 : 8'h00;
	$readmemh("lut.hex", emu.lcd.lcd_color_lut.lut);
	emu.sdo_extra = extra;
	@(posedge emu.pll_locked);
	#300000000;                     // the SDRAM controller's 200 us
	emu.hps_io.status[15:14] = 2'(model);
	emu.hps_io.ready = 1;
	@(posedge emu.cart_download);
	for (int q = 0; q < 100; q++) begin @(posedge clk); if (emu.reset) q = 0; end   // the save file follows the ROM
	run = 1;
	#2000000;
	emu.hps_io.status[25] = 0;
	emu.sdo_ff = (ff != 0);
	if (sv != 0) fork begin : saver
		forever begin
			repeat (2000) @(posedge clk);
			emu.hps_io.status[10] = 1; repeat (4) @(posedge clk); emu.hps_io.status[10] = 0;
			wait (!emu.bk_state);
		end
	end join_none
	if (ss != 0) begin
		#(us * 1000000.0);
		$fdisplay(f, "-1 SAVE"); emu.hps_io.status[28] = 1; @(posedge emu.sleep_savestate); @(negedge emu.sleep_savestate); $fdisplay(f, "-1 SAVED"); emu.hps_io.status[28] = 0;
		#(us * 1000000.0);
		$fdisplay(f, "-1 LOAD"); emu.hps_io.status[29] = 1; @(posedge emu.sleep_savestate); @(negedge emu.sleep_savestate); $fdisplay(f, "-1 LOADED"); emu.hps_io.status[29] = 0;
	end
	#(us * 1000000.0);
	$display("boot ROM left %b", !emu.gb.boot_rom_enabled);
	$display("ticks %0d clk_sys %0d loops %0d frames %0d speed %b act %0d ref %0d save words %0d wrong %0d ddr w %0d r %0d read data off clk_sys %0d", tick, cyc, loops, frames,
		emu.speed, n_act, n_ref, emu.hps_io.got, emu.hps_io.bad, n_dw, n_dr, n_off);
	$fclose(f);
	$finish;
end
endmodule
