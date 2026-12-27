// SPDX-License-Identifier: GPL-3.0-or-later
// For tb/de25/c16_machine.sh: `emu` itself with stand-ins for hps_io, the PLLs and the RAMs, built once from upstream's
// text and once from the DE25's. Same loads, disks, tape, keys and settings on the same clocks; the hashes must agree.
`timescale 1ns/1ns
module tb;
parameter integer MCLK = 12;                 // millions of clk_sys after the loads
integer seed = 1, bytes = 12000;
integer n = 0;                               // clk_sys cycles
reg CLK_50M = 0; wire PLL_REFCLK = 0, PLL_REFRST = 0;
reg RESET = 1; wire [45:0] HPS_BUS;
reg clk = 0, vid = 0;                        // clk_sys moves one unit after CLK_VIDEO
initial forever begin vid = 1; #1 clk = 1; #1 vid = 0; #2 vid = 1; #1 clk = 0; #1 vid = 0; #2; end

wire CLK_VIDEO, CE_PIXEL, VGA_HS, VGA_VS, VGA_DE, VGA_F1, VGA_SCALER, VGA_DISABLE, HDMI_FREEZE, HDMI_BLACKOUT, HDMI_BOB_DEINT, LED_USER, AUDIO_S;
wire [12:0] VIDEO_ARX, VIDEO_ARY; wire [7:0] VGA_R, VGA_G, VGA_B; wire [1:0] VGA_SL, LED_POWER, LED_DISK, BUTTONS, AUDIO_MIX;
wire [11:0] HDMI_WIDTH = 1920, HDMI_HEIGHT = 1080, LFB_WIDTH = 0, LFB_HEIGHT = 0; wire [5:0] LFB_FMT = 0; wire [31:0] LFB_BASE = 0; wire [13:0] LFB_STRIDE = 0;
wire CLK_AUDIO = 0; wire [15:0] AUDIO_L, AUDIO_R; wire [3:0] ADC_BUS; wire SD_SCK, SD_MOSI, SD_MISO = 0, SD_CS, SD_CD = 0;
wire DDRAM_CLK, DDRAM_BUSY = 0, DDRAM_RD, DDRAM_WE; wire [7:0] DDRAM_BURSTCNT, DDRAM_BE; wire [28:0] DDRAM_ADDR; wire [63:0] DDRAM_DIN;
reg [63:0] DDRAM_DOUT = 0; reg DDRAM_DOUT_READY = 0;
wire SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nCS, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nWE; wire [12:0] SDRAM_A; wire [1:0] SDRAM_BA; wire [15:0] SDRAM_DQ;
wire UART_CTS = 0, UART_RTS, UART_RXD = 1, UART_TXD, UART_DTR, UART_DSR = 0; wire [6:0] USER_IN = 7'h7f, USER_OUT; wire OSD_STATUS = 0;
emu emu(.*);

// ---- the tape image's memory
reg [7:0] mem [0:65535]; integer k, lat = 0; reg [28:0] ra;
always @(posedge clk) begin
	DDRAM_DOUT_READY <= 0;
	if (DDRAM_WE) for (k = 0; k < 8; k = k + 1) if (DDRAM_BE[k]) mem[{DDRAM_ADDR[12:0], 3'd0} + k] <= DDRAM_DIN[k*8 +: 8];
	if (DDRAM_RD) begin ra <= DDRAM_ADDR; lat <= 30; end
	else if (lat > 0) begin
		lat <= lat - 1;
		if (lat == 1) begin DDRAM_DOUT_READY <= 1; for (k = 0; k < 8; k = k + 1) DDRAM_DOUT[k*8 +: 8] <= mem[{ra[12:0], 3'd0} + k]; end
	end
end

// ---- what hps_io hands to the core, moved between two edges
reg [127:0] status = 0; reg [15:0] joya = 0, joyb = 0; reg [10:0] ps2_key = 0; reg fscan = 0;
reg ioctl_download = 0, ioctl_wr = 0; reg [7:0] ioctl_index = 0, ioctl_dout = 0; reg [24:0] ioctl_addr = 0;
reg [1:0] sd_ack = 0, img_mounted = 0; reg [13:0] sd_buff_addr = 0; reg [7:0] sd_buff_dout = 0; reg sd_buff_wr = 0; reg [31:0] img_size = 0;
wire [31:0] sd_lba[2]; wire [5:0] sd_blk_cnt[2]; wire [1:0] sd_rd, sd_wr; wire [7:0] sd_buff_din[2];
reg [31:0] r = 32'h1badcafe; reg [31:0] rs = 32'h2468ace1;
function automatic [31:0] nxt(input [31:0] x); reg [31:0] y; begin y = x ^ (x << 13); y = y ^ (y >> 17); nxt = y ^ (y << 5); end endfunction
task automatic step(input integer c); begin repeat (c) @(posedge clk); #1; end endtask
reg [7:0] rom16 [0:16383], romd [0:16383];
task automatic put(input [24:0] a, input [7:0] d, input integer gap); begin
	ioctl_addr = a; ioctl_dout = d; ioctl_wr = 1; step(1); ioctl_wr = 0; step(gap);
end endtask
integer i, j, hs_n = 0;
initial begin
	if (!$value$plusargs("seed=%d", seed)) seed = 1;
	if (!$value$plusargs("tape=%d", bytes)) bytes = 12000;
	r = r ^ (seed * 32'h9e3779b1); rs = nxt(r);
	$readmemh("c16.hex", rom16); $readmemh("drive.hex", romd);
	status[9] = 1; status[13] = 1; status[15] = 1; status[17] = 1;
	step(100); RESET = 0; step(20);
	ioctl_index = 8'h81; ioctl_download = 1; step(4);         // a cartridge: other bytes than the function ROMs
	for (i = 0; i < 32768; i = i + 1) put(i, i * 7 + (i >> 8), 3);
	ioctl_download = 0; step(20);
	ioctl_index = 8'h03; ioctl_download = 1; step(4);         // drive ROM, kernal, BASIC, function low and high
	for (i = 0; i < 81920; i = i + 1) put(i, i < 16384 ? romd[i] : i < 32768 ? rom16[i - 16384] : i * 13 + (i >> 9), 3);
	ioctl_download = 0; step(20);
	ioctl_index = 8'h07; ioctl_download = 1; step(4);         // a filter curve
	for (i = 0; i < 6144; i = i + 1) put(i, i[0] ? 8'(i >> 7) : 8'(i * 3), 3);
	ioctl_download = 0; step(20);
	ioctl_index = 8'h01; ioctl_download = 1; step(4);         // the program's page into the RAM below
	put(0, 8'h00, 3); put(1, 8'hfc, 3);
	for (i = 0; i < 256; i = i + 1) put(i + 2, rom16[16'h3c00 + i], 3);
	ioctl_download = 0; step(40);
	ioctl_index = 8'h41; ioctl_download = 1; step(4);         // a tape
	for (i = 0; i < bytes; i = i + 1) begin r = nxt(r); put(i, i == 12 ? 8'd1 : i < 20 ? 8'h41 : 8'h02 + (r[12:8]), 63); end
	ioctl_download = 0; step(20);
	img_size = 174848; img_mounted = 2'b01; step(8); img_mounted = 2'b10; step(8); img_mounted = 0;
	for (i = 0; i < MCLK * 20; i = i + 1) begin
		step(50000); r = nxt(r); joya = r[4:0] & r[9:5]; joyb = r[14:10] & r[19:15]; ps2_key = {~ps2_key[10], r[20], 1'b0, r[27:20] & 8'h7f};
		if (i % 20 == 13) begin
			r = nxt(r); status[4:2] = r[2:0] % 6; status[5] = r[3]; status[15:14] = r[5:4]; status[20:19] = r[7:6]; status[24:23] = r[9:8]; status[26:25] = r[11:10];
			status[43] = r[12]; status[49] = r[13]; status[45] = r[14]; status[34] = r[15]; status[33:32] = r[17:16]; status[37:35] = r[20:18]; status[40:38] = r[23:21] % 6;
		end
	end
	report; $finish;
end
// ---- the disks: 32 blocks a request; a track that is written goes into the hash
integer q, d, rds[2], wrs[2]; reg [7:0] img [0:1][0:42][0:8191]; reg [1:0] was; reg w; reg [6:0] t;
initial begin
	rds[0] = 0; rds[1] = 0; wrs[0] = 0; wrs[1] = 0;
	#1000; for (d = 0; d < 2; d = d + 1) for (i2 = 0; i2 < 43; i2 = i2 + 1) for (q = 0; q < 8192; q = q + 1) begin
		rs = nxt(rs); img[d][i2][q] = q == 0 ? 8'h00 : q == 1 ? 8'h1e : (q % 340) < 6 ? 8'hff : rs[7:0]; end
	forever begin
		step(1);
		for (d = 0; d < 2; d = d + 1) if (sd_rd[d] | sd_wr[d]) begin
			w = sd_wr[d]; t = sd_lba[d][6:0] % 43; step(300); h_sd = {h_sd[62:0], h_sd[63]} ^ {sd_lba[d], w, sd_blk_cnt[d]};
			if (w) wrs[d] = wrs[d] + 1; else rds[d] = rds[d] + 1;
			sd_ack[d] = 1; step(4);
			for (q = 0; q < 8192; q = q + 1) begin
				sd_buff_addr = q; sd_buff_dout = img[d][t][q]; sd_buff_wr = ~w; step(1); sd_buff_wr = 0; step(4);
				if (w) begin img[d][t][q] = q < 2 ? img[d][t][q] : sd_buff_din[d]; h_sd = {h_sd[62:0], h_sd[63] ^ h_sd[4]} ^ sd_buff_din[d]; end
			end
			sd_ack[d] = 0; step(4);
		end
	end
end
integer i2;

// ---- hashes and coverage
// tap_loaded falls when the reader has the last byte, which the two DDR clients need not have on the same clock; it goes to
// the LED and a menu line only, so both are counted
integer lamp = 0, loaded = 0;
reg [63:0] h_vid = 1, h_aud = 1, h_bus = 1, h_sd = 1, h_misc = 1;
integer pix = 0, pals = 0, tape = 0, tones = 0, banks = 0, iec = 0, port = 0, line = 0; reg [15:0] al; reg [3:0] rb; reg p0, c0, d0, m0;
always @(posedge vid) begin
	#3;                                      // after clk_sys and what follows from it
	h_vid = {h_vid[62:0], h_vid[63] ^ h_vid[3]} ^ {VIDEO_ARX, VIDEO_ARY, VGA_SL, CE_PIXEL, VGA_HS, VGA_VS, VGA_DE, VGA_R, VGA_G, VGA_B};
	if (VGA_DE && CE_PIXEL && |{VGA_R, VGA_G, VGA_B}) pix = pix + 1;
end
always @(negedge clk) begin
	#2; n = n + 1;
	h_aud = {h_aud[62:0], h_aud[63] ^ h_aud[3]} ^ {AUDIO_L, AUDIO_R};
	h_bus = {h_bus[62:0], h_bus[63] ^ h_bus[3]} ^ {emu.c16_addr, emu.c16_dout, emu.c16_din, emu.c16_rnw, emu.c16_mux, emu.c16_ras, emu.c16_cas, emu.cs0, emu.cs1, emu.pal};
	h_misc = {h_misc[62:0], h_misc[63] ^ h_misc[3]} ^ {emu.led_disk, emu.ce_c1541, emu.cass_read, emu.cass_sense, emu.cass_motor, emu.c1541_iec_data_o, emu.c1541_iec_clk_o,
		emu.c16_iec_atn_o, emu.c16_iec_data_o, emu.c16_iec_clk_o, sd_rd, sd_wr, emu.model, emu.rom_loaded, USER_OUT};
	if (LED_USER) lamp = lamp + 1; if (emu.tap_loaded) loaded = loaded + 1;
	if (al != AUDIO_L) tones = tones + 1; if (rb != {emu.romh, emu.roml}) banks = banks + 1; if (p0 != emu.pal) pals = pals + 1;
	if (c0 != emu.cass_read) tape = tape + 1; if (d0 != emu.c1541_iec_data_o) iec = iec + 1; if (m0 != emu.cass_motor) port = port + 1;
	al = AUDIO_L; rb = {emu.romh, emu.roml}; p0 = emu.pal; c0 = emu.cass_read; d0 = emu.c1541_iec_data_o; m0 = emu.cass_motor;
	if (n >= t0 && n < t1) begin
		// not the FIFO's filling: the two DDR clients need not take the same number of clocks
		sig = {emu.c1530.cass_run, emu.tap_reset, emu.tap_loaded, emu.tap_finish, emu.cass_read, emu.cass_sense, emu.cass_motor, emu.key_play,
			emu.c1541_iec_data_o, emu.c1541_iec_clk_o, LED_USER};
		if (sig != sig0) $display("T %0d run/reset/loaded/error %b read/sense/motor/key %b iec %b led %b   cpu %h %b %h", n, sig[10:7], sig[6:3], sig[2:1], sig[0], emu.c16_addr, emu.c16_rnw, emu.c16_din);
		sig0 = sig;
		if (n % 100 == 0) $display("T %0d video %h audio %h bus %h disk %h other %h", n, h_vid, h_aud, h_bus, h_sd, h_misc);
		if (fine) $display("T %0d addr %h dout %h din %h rnw %b mux/ras/cas %b cs %b pal %b ram %h kernal %h %h basic %h func %h %h cart %h %h cass %h reset %b dl %b %h", n, emu.c16_addr, emu.c16_dout, emu.c16_din,
			emu.c16_rnw, {emu.c16_mux, emu.c16_ras, emu.c16_cas}, {emu.cs0, emu.cs1}, emu.pal, emu.ram_dout, emu.kernal0_dout, emu.kernal1_dout, emu.basic_dout, emu.fl_dout, emu.fh_dout,
			emu.cartl_dout, emu.carth_dout, emu.cass_dout, emu.reset, ioctl_wr, ioctl_addr);
	end
	if (n % 250000 == 0) $display("%0d video %h audio %h bus %h disk %h other %h", n, h_vid, h_aud, h_bus, h_sd, h_misc);
end
// +from=N +to=M [+fine]: the tape, the serial bus and the hashes, clock by clock (T lines)
integer t0 = 0, t1 = 0; reg fine = 0; initial fine = $test$plusargs("fine"); reg [10:0] sig = 0, sig0 = 0;
initial begin if (!$value$plusargs("from=%d", t0)) t0 = 0; if (!$value$plusargs("to=%d", t1)) t1 = 0; end
task report; begin
	$display("work: pixels %0d, audio steps %0d, bank switches %0d, TV changes %0d, motor switches %0d, tape edges %0d, serial bus edges %0d, tracks read %0d %0d, written %0d %0d",
		pix, tones, banks, pals, port, tape, iec, rds[0], rds[1], wrs[0], wrs[1]);
	$display("lamp %0d", lamp); $display("loaded %0d", loaded);
	$display("work %0s", (pix > 100000 && tones > 200 * MCLK && banks > 5 && pals > 1 && port > 20 && tape > 20 && iec > 20 && rds[0] > 3 && rds[1] > 3 && wrs[0] + wrs[1] > 1) ? "enough" : "TOO LITTLE");
end endtask
endmodule

module hps_io #(parameter CONF_STR = "", VDNUM = 2, BLKSZ = 1)
(
	input clk_sys, inout [45:0] HPS_BUS, output [1:0] buttons, output [127:0] status, input [15:0] status_menumask, output forced_scandoubler, inout [21:0] gamma_bus,
	output [10:0] ps2_key, output ioctl_download, output [7:0] ioctl_index, output ioctl_wr, output [24:0] ioctl_addr, output [7:0] ioctl_dout, input ioctl_wait,
	input [31:0] sd_lba[2], input [5:0] sd_blk_cnt[2], input [1:0] sd_rd, input [1:0] sd_wr, output [1:0] sd_ack, output [13:0] sd_buff_addr, output [7:0] sd_buff_dout,
	input [7:0] sd_buff_din[2], output sd_buff_wr, output [1:0] img_mounted, output img_readonly, output [31:0] img_size, output [15:0] joystick_0, output [15:0] joystick_1
);
assign buttons = 0, status = tb.status, forced_scandoubler = 0, gamma_bus[20:0] = 0, ps2_key = tb.ps2_key, ioctl_download = tb.ioctl_download, ioctl_index = tb.ioctl_index,
	ioctl_wr = tb.ioctl_wr, ioctl_addr = tb.ioctl_addr, ioctl_dout = tb.ioctl_dout, sd_ack = tb.sd_ack, sd_buff_addr = tb.sd_buff_addr, sd_buff_dout = tb.sd_buff_dout,
	sd_buff_wr = tb.sd_buff_wr, img_mounted = tb.img_mounted, img_readonly = 0, img_size = tb.img_size, joystick_0 = tb.joya, joystick_1 = tb.joyb;
assign tb.sd_lba = sd_lba, tb.sd_blk_cnt = sd_blk_cnt, tb.sd_rd = sd_rd, tb.sd_wr = sd_wr, tb.sd_buff_din = sd_buff_din;
endmodule

`ifdef MISTER_DE25
module pll(input refclk, rst, refclk_ntsc, rst_ntsc, ntsc, parked, ddr_idle, output quiesce, outclk_0, outclk_1, outclk_2, locked, output [6:0] status);
assign quiesce = 0, outclk_0 = tb.clk, outclk_1 = tb.vid, outclk_2 = 0, locked = 1, status = 0;
endmodule
`else
module pll(input refclk, output outclk_0, outclk_1, input [63:0] reconfig_to_pll, output [63:0] reconfig_from_pll, output locked);
assign outclk_0 = tb.clk, outclk_1 = tb.vid, locked = 1, reconfig_from_pll = 0;
endmodule
module pll_cfg(input mgmt_clk, mgmt_reset, output mgmt_waitrequest, input mgmt_read, output [31:0] mgmt_readdata, input mgmt_write, input [5:0] mgmt_address,
	input [31:0] mgmt_writedata, output [63:0] reconfig_to_pll, input [63:0] reconfig_from_pll);
assign mgmt_waitrequest = 0, mgmt_readdata = 0, reconfig_to_pll = 0;
endmodule
module ltc2308_tape #(parameter CLK_RATE = 1)(input clk, inout [3:0] ADC_BUS, output dout, output active);
assign dout = 0, active = 0;
endmodule
`endif

// the VHDL RAMs, alike in both builds: tb/de25/c16_vhdl.sh compares the two texts
module gen_dpram #(parameter addr_width_g = 8, data_width_g = 8)(input [addr_width_g-1:0] address_a, address_b, input clock_a, clock_b, input [data_width_g-1:0] data_a, data_b,
	input enable_a, enable_b, wren_a, wren_b, output [data_width_g-1:0] q_a, q_b, input cs_a, cs_b);
reg [data_width_g-1:0] m [0:2**addr_width_g-1]; reg [data_width_g-1:0] q;
always @(posedge clock_b) begin if (wren_a) m[address_a] <= data_a; if (wren_b) m[address_b] <= data_b; q <= wren_b ? data_b : m[address_b]; end
assign q_a = 0, q_b = cs_b ? q : 8'hff;
endmodule
module gen_rom #(parameter INIT_FILE = "", ADDR_WIDTH = 14, DATA_WIDTH = 8)(input wrclock, input [ADDR_WIDTH-1:0] wraddress, input [DATA_WIDTH-1:0] data, input wren,
	input rdclock, input [ADDR_WIDTH-1:0] rdaddress, output [DATA_WIDTH-1:0] q, input cs);
reg [DATA_WIDTH-1:0] m [0:2**ADDR_WIDTH-1]; reg [DATA_WIDTH-1:0] o;
always @(posedge wrclock) if (wren) m[wraddress] <= data;
always @(posedge rdclock) o <= m[rdaddress];
assign q = cs ? o : 8'hff;
endmodule
`ifdef MISTER_DE25
module a5_dpram_difclk #(parameter addr_width_a = 8, data_width_a = 8, addr_width_b = 8, data_width_b = 8, mem_init_file = " ")(input clock0, input [addr_width_a-1:0] address_a,
	input [data_width_a-1:0] data_a, input enable_a, wren_a, output [data_width_a-1:0] q_a, input cs_a, clock1, input [addr_width_b-1:0] address_b, input [data_width_b-1:0] data_b,
	input enable_b, wren_b, output [data_width_b-1:0] q_b, input cs_b);
reg [data_width_a-1:0] m [0:2**addr_width_a-1]; reg [data_width_b-1:0] o;
always @(posedge clock0) if (wren_a) m[address_a] <= data_a;
always @(posedge clock1) o <= m[address_b];
assign q_a = 0, q_b = o;
endmodule
`endif
