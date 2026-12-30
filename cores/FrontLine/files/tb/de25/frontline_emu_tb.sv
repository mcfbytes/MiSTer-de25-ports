// SPDX-License-Identifier: GPL-3.0-or-later
// This board's emu with the real hps_io, started as Main starts an MRA of this core, beside upstream's emu (frontline_ref.py) on the same
// clocks and with the same inputs. Before every edge of the 48 and the 32 MHz clock the pairs below must be equal.
//   +rom=FILE +mod=HEX (index 1) +dip=HEX (three switch bytes) +st=HEX the menu's options +frames=N +play (keys, sticks, pause, menu, hiscore set)
//   +ppm=FILE,FRAME writes that frame of this board's scaler input   +tol=N lets N differences pass (what is counted then is shown)
`timescale 1ns/1ps
module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output locked);
assign outclk_0 = frontline_emu_tb.c48, outclk_1 = frontline_emu_tb.c32, locked = frontline_emu_tb.lock;
endmodule
module up_pll(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output outclk_3, output outclk_4);
assign outclk_0 = frontline_emu_tb.c48, outclk_1 = frontline_emu_tb.c32, outclk_2 = 0, outclk_3 = 0, outclk_4 = 0;
endmodule
`define H frontline_emu_tb.dut.hps_io
module up_hps_io #(parameter CONF_STR = "") (input clk_sys, inout [48:0] HPS_BUS, inout [35:0] EXT_BUS, output [1:0] buttons, output [63:0] status,
	input [15:0] status_menumask, output forced_scandoubler, inout [21:0] gamma_bus, output direct_video, input video_rotated,
	output ioctl_download, output ioctl_upload, input ioctl_upload_req, output ioctl_wr, output [24:0] ioctl_addr, output [7:0] ioctl_dout,
	input [7:0] ioctl_din, output [7:0] ioctl_index, input ioctl_wait, output [15:0] joystick_l_analog_0, output [15:0] joystick_r_analog_0, output [15:0] joystick_0);
assign buttons = `H.buttons, status = `H.status[63:0], forced_scandoubler = `H.forced_scandoubler, direct_video = `H.direct_video, gamma_bus[20:0] = '0;
assign ioctl_download = `H.ioctl_download, ioctl_upload = `H.ioctl_upload, ioctl_wr = `H.ioctl_wr, ioctl_addr = `H.ioctl_addr[24:0];
assign ioctl_dout = `H.ioctl_dout, ioctl_index = `H.ioctl_index[7:0], joystick_0 = `H.joystick_0[15:0];
assign joystick_l_analog_0 = `H.joystick_l_analog_0, joystick_r_analog_0 = `H.joystick_r_analog_0;
endmodule

module frontline_emu_tb;
reg c48 = 0, c32 = 0, lock = 0, rst = 1, osd = 0;
int unsigned PH = 0;      // where in the common 62.5 ns the lock comes
initial begin
	#100;
	forever begin      // edges of 48 MHz at 0, 20.833, 41.667, of 32 MHz at 0 and 31.25 ns
		{c48, c32} = 2'b11; #10.416 c48 = 0; #5.209 c32 = 0; #5.208 c48 = 1; #10.417 {c48, c32} = 2'b01; #10.417 c48 = 1; #5.208 c32 = 0; #5.208 c48 = 0; #10.417;
	end
end
initial begin void'($value$plusargs("lockat=%d", PH)); #(1000 + PH) lock = 1; end
wire clk = c48;
wire [383:0] bus;
wire [7:0] r0, g0, b0, r1, g1, b1; wire hs0, vs0, de0, ce0, hs1, vs1, de1, ce1; wire [1:0] sl0, sl1; wire [15:0] l0, a0, l1, a1; wire [12:0] ax0, ay0, ax1, ay1;
wire dwe0, dwe1; wire [28:0] dad0, dad1; wire [63:0] ddi0, ddi1; wire [7:0] dbe0, dbe1; wire fb0, fb1;
emu dut(.CLK_50M(c48), .RESET(rst), .HPS_BUS(bus), .OSD_STATUS(osd), .VGA_R(r0), .VGA_G(g0), .VGA_B(b0), .VGA_HS(hs0), .VGA_VS(vs0), .VGA_DE(de0), .CE_PIXEL(ce0),
	.VGA_SL(sl0), .VIDEO_ARX(ax0), .VIDEO_ARY(ay0), .AUDIO_L(l0), .AUDIO_R(a0), .DDRAM_BUSY(1'b0), .DDRAM_WE(dwe0), .DDRAM_ADDR(dad0), .DDRAM_DIN(ddi0),
	.DDRAM_BE(dbe0), .FB_EN(fb0), .FB_VBL(1'b0), .FB_LL(1'b0), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080));
up_emu up(.CLK_50M(c48), .RESET(rst), .OSD_STATUS(osd), .VGA_R(r1), .VGA_G(g1), .VGA_B(b1), .VGA_HS(hs1), .VGA_VS(vs1), .VGA_DE(de1), .CE_PIXEL(ce1),
	.VGA_SL(sl1), .VIDEO_ARX(ax1), .VIDEO_ARY(ay1), .AUDIO_L(l1), .AUDIO_R(a1), .DDRAM_BUSY(1'b0), .DDRAM_WE(dwe1), .DDRAM_ADDR(dad1), .DDRAM_DIN(ddi1),
	.DDRAM_BE(dbe1), .FB_EN(fb1), .FB_VBL(1'b0), .FB_LL(1'b0), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080));

localparam N = 22;
string nm [N] = '{"board's picture", "sync and dividers", "scaler input", "sound", "main CPU bus", "main CPU data in", "sound CPU bus", "sound CPU data in", "68705 bus",
	"68705 ports", "interrupts and holds", "latches", "scroll", "layers", "sprites", "line buffers", "hit registers", "external ROM", "sound board latches", "sound chips",
	"pause and scores", "glue"};
wire [255:0] x0 [N], x1 [N];
`define D dut.tssj
`define U up.tssj
`define P(n, e) assign x0[n] = 256'(e(`D)), x1[n] = 256'(e(`U));
`define E0(t) {t.RED, t.GREEN, t.BLUE, t.MA, t.RGB}
`define E1(t) {t.H_SYNC, t.V_SYNC, t.H_BLANK, t.V_BLANK, t.syncbus_HN, t.syncbus_V, t.syncbus_PH, t.syncbus_HM, t.cencnt, t.mcpucnt, t.clkm_6MHZ, t.clkb_6MHZ, t.clkm_3MHZ, t.clkm_1p5MHZ, t.clkb_750HZ, t.core_pix_clk}
`define E4(t) {t.Z80A_addrbus, t.Z80A_databus_out, t.Z80A_WR, t.Z80A_RD, t.Z80A_MREQ, t.Z80A_IOREQ, t.Z80A_M1, t.Z80A_RFSH}
`define E5(t) {t.Z80A_databus_in & {8{!t.Z80A_RD}}, t.Z80A_MROM_out, t.Z80A_BROM_out, t.PROT_DATA}
`define E6(t) {t.EXT_SOUND.Z80B_addrbus, t.EXT_SOUND.Z80B_databus_out, t.EXT_SOUND.Z80B_WR, t.EXT_SOUND.Z80B_RD, t.EXT_SOUND.Z80B_M1, t.EXT_SOUND.Z80B_IOREQ}
`define E7(t) {t.EXT_SOUND.Z80B_databus_in, t.EXT_SOUND.SND_RAM_out}
`define E8(t) {t.mcu_rom_addr, t.mcu_rom_data, t.MCU68705.reg_a, t.MCU68705.reg_x, t.MCU68705.reg_pc}
`define E9(t) {t.mcu_port_a_out, t.mcu_port_b_out, t.mcu_port_a_ddr, t.mcu_port_b_ddr, t.mcu_dma_addr, t.mcu_port_c_in}
`define E10(t) {t.rZ80A_INT, t.Z80A_INT, t.Z80A_BUSAK, t.mcu_busrq_n, t.EXT_SOUND.Z80B_INT, t.EXT_SOUND.Z80B_NMI, t.WD_RESET}
`define E11(t) {t.BANK_SEL, t.SOUND_STOP, t.COIN_LOCK, t.CCH1, t.CCH2, t.CCH3, t.MD0, t.MD1, t.MD2, t.MD3, t.PRIORITY, t.ALP_PROT, t.U46A_Q, t.SN1OFF, t.SN2OFF, t.SN3OFF, t.HINV, t.VINV}
`define E12(t) {t.DHPH1, t.DHPH3, t.DHPH5, t.DVPH3, t.DVPH5, t.DVPH7, t.S_DATA, t.SCD, t.CD_CHA, t.CD_out, t.syncbus.DH1, t.syncbus.DH2, t.syncbus.DH3}
`define E13(t) {t.SN1, t.SN2, t.SN3, t.SN11_in, t.SN12_in, t.SN13_in, t.SN21_in, t.SN22_in, t.SN23_in, t.SN31_in, t.SN32_in, t.SN33_in, t.CRD, t.CGD, t.CBD, t.VRAM_ADDR}
`define O(t) t.TSJ_OBJ_BUS
`define E14(t) {t.OB, t.HITOB, t.OBJ_CHA, t.OBJ_CINV, `O(t).OD, `O(t).OD_PH1, `O(t).OD_PH5, `O(t).OD_PH7, `O(t).OBJOFF, `O(t).OBJEX, `O(t).VINVx, `O(t).HINVx, `O(t).OMD, `O(t).QBUS}
`define E15(t) {`O(t).OD_L1, `O(t).OD_L2, `O(t).LNSL, `O(t).LNSL1, `O(t).LNSL2, `O(t).line_clock, `O(t).LBUF1_DATA_OUT, `O(t).LBUF2_DATA_OUT, `O(t).LBUF1_ADDR, `O(t).LBUF2_ADDR, `O(t).LBUF1_DATA_IN, `O(t).LBUF2_DATA_IN}
`define E16(t) {t.HB.HITREG, t.HB.HITON, t.HB.HD, t.HB.hit_data_array[0] & {8{t.HTCLR}}, t.HB.hit_data_array[1] & {8{t.HTCLR}}, t.HB.hit_data_array[2] & {8{t.HTCLR}}, t.HB.hit_data_array[3] & {8{t.HTCLR}}, t.HIT_DATA}
`define E17(t) {t.D509, t.D50A, t.EXT_ROM_ADDR, t.EXT_DATA}
`define E18(t) {t.EXT_SOUND.DATA5000, t.EXT_SOUND.DB2, t.EXT_SOUND.DB3, t.EXT_SOUND.int_counter, t.EXT_SOUND.int_freq}
`define E19(t) {t.sound_outAY0, t.sound_outAY1, t.sound_outAY2, t.sound_outAY3, t.AY1_IOA_out, t.AY2_IOA_out, t.AY_0_databus_out, t.audio_snd, t.audio_snd_ext}
`define E21(t) {t.GLUE.q7a, t.GLUE.q7b, t.GLUE.q18a_q, t.GLUE.u9_latch, t.GLUE.u13_latch, t.mcu_bs_dout}
`P(0, `E0) `P(1, `E1) `P(4, `E4) `P(5, `E5) `P(6, `E6) `P(7, `E7) `P(8, `E8) `P(9, `E9) `P(10, `E10) `P(11, `E11) `P(12, `E12) `P(13, `E13) `P(14, `E14) `P(15, `E15)
`P(16, `E16) `P(17, `E17) `P(18, `E18) `P(19, `E19) `P(21, `E21)
assign x0[2] = 256'({r0, g0, b0, hs0, vs0, de0, ce0, sl0, ax0, ay0, fb0}), x1[2] = 256'({r1, g1, b1, hs1, vs1, de1, ce1, sl1, ax1, ay1, fb1});
assign x0[3] = 256'({l0, a0}), x1[3] = 256'({l1, a1});
assign x0[20] = 256'({dut.pause_cpu, dut.rgb_out, dut.hs_address, dut.hs_data_in, dut.hs_write, dut.ioctl_din, dut.ioctl_upload_req, dut.ts_aim0, dut.ts_move0, dut.ts_fire0, dut.ts_l0});
assign x1[20] = 256'({up.pause_cpu, up.rgb_out, up.hs_address, up.hs_data_in, up.hs_write, up.ioctl_din, up.ioctl_upload_req, up.ts_aim0, up.ts_move0, up.ts_fire0, up.ts_l0});

longint unsigned n48 = 0, n32 = 0; int unsigned bad [N], TOL = 0, total = 0, ch [N]; reg [255:0] was [N]; reg on = 0;
initial for (int i = 0; i < N; i++) begin bad[i] = 0; ch[i] = 0; was[i] = 0; end
task automatic look(input bit w); 
	for (int i = 0; i < N; i++) begin
		if (x0[i] !== x1[i]) begin
			if (bad[i] < 1) $display("first difference: %s, clock %0d (%s), dot %0d line %0d: %h, upstream %h", nm[i], n48, w ? "48" : "32", `D.syncbus.HPIX, `D.syncbus.VPIX, x0[i], x1[i]);
			bad[i]++; total++;
			if (total > TOL + 200000) begin report(); $finish; end
		end
		if (w && x0[i] !== was[i]) ch[i]++;
		if (w) was[i] = x0[i];
	end
endtask
always @(posedge c48) begin n48 <= n48 + 1; if (on) look(1); end
always @(posedge c32) begin n32 <= n32 + 1; if (on) look(0); end

// a simulator sees an edge when a net gets its first value; a device that comes out of its configuration has none
initial #50 up.tssj.EX_COUNTER = 0;

// the turned picture's words, in their order
reg [100:0] q [$]; int unsigned nd0 = 0, nd1 = 0, badd = 0;
always @(posedge c48) if (on) begin
	if (dwe1) begin q.push_back({dad1, ddi1, dbe1}); nd1++; end
	if (dwe0) begin nd0++; if (q.size() == 0) badd++; else begin automatic reg [100:0] w = q.pop_front(); if (w !== {dad0, ddi0, dbe0}) begin badd++; if (badd < 3) $display("DDR word %0d: %h, upstream %h", nd0, {dad0, ddi0, dbe0}, w); end end end
end

// ---- the link: downloads by the OCRAM player's frames, option and pad words straight on the bus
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
task automatic word(input [15:0] v); io_d <= v; @(posedge clk) io_st <= 1; @(posedge clk) io_st <= 0; repeat (6) @(posedge clk); endtask
task automatic uio(input [15:0] op, input [127:0] v, input int n);
	@(posedge clk) io_en <= 1; repeat (3) @(posedge clk);
	word(op); for (int i = 0; i < n; i++) word(v[i*16 +: 16]);
	io_en <= 0; repeat (6) @(posedge clk);
endtask

int unsigned nfire = 0; always @(posedge clk) if (dut.ts_fire0) nfire <= nfire + 1;
int unsigned fr = 0, lit = 0, dots = 0, litf = 0, loud = 0; reg vq = 0;
string PPM = ""; int PF = -1, fd = 0;
always @(posedge clk) begin
	vq <= vs0; if (vs0 && !vq) begin fr <= fr + 1; litf <= lit; lit <= 0; if (fd != 0 && PF == int'(fr)) begin $fclose(fd); fd = 0; end end
	else if (ce0 && de0) begin dots <= dots + 1; if ({r0, g0, b0} != 0) lit <= lit + 1; end
	if (fd != 0 && PF == int'(fr) + 1 - 1 && ce0 && de0) $fwrite(fd, "%02x%02x%02x\n", r0, g0, b0);
	if (l0 != 0) loud <= loud + 1;
end
task automatic report();
	for (int i = 0; i < N; i++) $display("%s %-22s %0d differences, changed %0d times", bad[i] == 0 ? "ok  " : "DIFF", nm[i], bad[i], ch[i]);
	$display("%s DDR words %0d and %0d, %0d differences", badd == 0 ? "ok  " : "DIFF", nd0, nd1, badd);
	for (int i = 0; i < N; i++) if (ch[i] == 0 && !(i inside {8, 9, 21} && !MOD[2])) begin $display("FAIL %s never moved", nm[i]); wrong++; end
	$display("%s: frontline_emu, %0d differences, %0d other faults, %0d clocks of 48 MHz, %0d frames, %0d dots lit in the last, sound on for %0d",
		total <= TOL && badd == 0 && wrong == 0 ? "PASS" : "FAIL", total, wrong, n48, fr, litf, loud);
endtask

bit [7:0] MOD = 8'h04; bit [127:0] ST = 0; int FRAMES = 6, SKIP = 0; string ROM = "rom.bin"; bit [23:0] DIP = 24'hFFFFFF;
function automatic [15:0] pins; pins = ~{dut.tssj.P1CONTROLS}; endfunction
initial begin int f, size, k, badp; string s;
	void'($value$plusargs("rom=%s", ROM)); void'($value$plusargs("mod=%h", MOD)); void'($value$plusargs("st=%h", ST)); void'($value$plusargs("frames=%d", FRAMES));
	void'($value$plusargs("dip=%h", DIP)); void'($value$plusargs("tol=%d", TOL)); void'($value$plusargs("ppm=%s", PPM)); void'($value$plusargs("ppmframe=%d", PF)); void'($value$plusargs("skip=%d", SKIP));
	if (PPM != "") fd = $fopen(PPM, "w");
	#5000 rst = 0; repeat (100) @(posedge clk);
	ck("both dividers run", `D.run48 && `D.run32);
	uio(16'h1E, ST | 128'd1, 8);
	f = $fopen(ROM, "rb"); size = $fread(img, f); $fclose(f);
	ck("the ROM set has 1E000 bytes", size == 'h1E000); load(16'd0, size);
	img[0] = MOD; load(16'd1, 1);
	img[0] = 0; img[1] = DIP[23:16]; img[2] = DIP[15:8]; img[3] = DIP[7:0]; img[4] = 0; img[5] = 0; img[6] = 8'h1F; load(16'd254, 7);
	ck("the game byte and the switches", dut.mod_other == MOD && dut.sw[1] == DIP[23:16] && dut.sw[2] == DIP[15:8] && dut.sw[3] == DIP[7:0]);
	if (SKIP == 0) on <= 1;
	uio(16'h1E, ST, 8);
	repeat (10) @(posedge clk);
	if (SKIP != 0) begin k = fr; while (int'(fr) < k + SKIP) @(posedge clk); on <= 1; end
	if ($test$plusargs("play")) begin
		k = fr; while (fr < k + 3) @(posedge clk);
		badp = 0;
		for (int i = 0; i < 16; i++) begin
			if (!$test$plusargs("nopad")) uio(16'h02, 128'd1 << i, 2);
			repeat (300) @(posedge clk);
			if (i != 11 && pins() !== 16'd1 << i) begin badp++; $display("     pad bit %0d: %h", i, pins()); end
			if (i == 11) begin ck("the pause button pauses", dut.pause_cpu); repeat (30000) @(posedge clk); uio(16'h02, 128'd0, 2); uio(16'h02, 128'h800, 2); end
			uio(16'h02, 128'd0, 2);
		end
		ck($sformatf("each pad button on its own input, %0d wrong", badp), badp == 0);
		// left stick down; the right one to the right, then up and left. The aim turns a step of 45 degrees every 12 ms
		uio(16'h1A, 128'h7F00_0000, 2); repeat (20) @(posedge clk); ck("the left stick moves", dut.ts_move0 == 4'b0100);
		uio(16'h3D, 128'h007F_0000, 2); repeat (1300000) @(posedge clk); ck("the right stick aims right", dut.ts_aim0 == 4'b0001 && pins()[12]);
		ck("and fires by itself if the menu says so", nfire > 0 == ST[36]);
		uio(16'h3D, 128'h9C9C_0000, 2); repeat (600000) @(posedge clk); ck("the aim is on its way to up and left", dut.ts_aim0 != 4'b0001 && dut.ts_aim0 != 0);
		uio(16'h3D, 128'h0000_0000, 2); uio(16'h1A, 128'h0000_0000, 2);
		osd <= 1; repeat (40000) @(posedge clk); ck("an open menu pauses", dut.pause_cpu); osd <= 0;
		repeat (3000) @(posedge clk); ck("and lets go", !dut.pause_cpu);
	end
	k = fr; while (int'(fr) < k + FRAMES) @(posedge clk);
	if ($test$plusargs("play")) begin
		uio(16'h1E, ST | 128'd1, 8); repeat (3000) @(posedge clk); ck("the menu's reset holds the board", `D.Z80A_addrbus == 0 && !`D.RESET_n);
		uio(16'h1E, ST, 8); repeat (400000) @(posedge clk); ck("and it starts again", `D.RESET_n && `D.Z80A_addrbus != 0);
	end
	repeat (20) @(posedge clk); ck("no DDR word is late", q.size() < 9);
	report(); $finish; forever @(posedge clk);
end
endmodule
