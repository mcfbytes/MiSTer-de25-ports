// SPDX-License-Identifier: GPL-3.0-or-later
// This board's emu beside upstream's (tb/de25/mp_ref.py), on the same clocks, with one stand-in for both hps_io: a ROM set of our own
// is loaded as the host loads it (index 1, 0, 254, 3, 4), then the picture, the sound, both CPUs' buses, the control latches and the
// score memory are compared before every edge of clk_sys.
//   +dir=DIR (mp_prog.py's files) +mod=N +frames=N +st=HEX the menu's options   +pause  +ref  the counts only: upstream against itself
`timescale 1ns/1ps
`define HPS(n) module n #(parameter CONF_STR = "", PS2DIV = 0, WIDE = 0, VDNUM = 1, BLKSZ = 2, PS2WE = 0, STRLEN = 0) ( \
	input clk_sys, inout [`HB:0] HPS_BUS, inout [35:0] EXT_BUS, inout [21:0] gamma_bus, output direct_video, input video_rotated, \
	output forced_scandoubler, output [1:0] buttons, output [31:0] status, input [15:0] status_menumask, output [10:0] ps2_key, \
	output [24:0] ps2_mouse, output ioctl_download, output ioctl_upload, input ioctl_upload_req, input [7:0] ioctl_upload_index, \
	input [7:0] ioctl_din, output ioctl_wr, output [24:0] ioctl_addr, output [7:0] ioctl_dout, input ioctl_wait, output [7:0] ioctl_index, \
	output [15:0] joystick_0, output [15:0] joystick_1, output [15:0] joystick_l_analog_0, output [15:0] joystick_r_analog_0, output [8:0] spinner_0); \
assign {direct_video, forced_scandoubler, buttons, ps2_key, gamma_bus} = '0; \
assign status = mp_lock_tb.st, ps2_mouse = mp_lock_tb.mouse, ioctl_download = mp_lock_tb.dl, ioctl_upload = mp_lock_tb.ul, ioctl_wr = mp_lock_tb.wr; \
assign ioctl_addr = mp_lock_tb.ad, ioctl_dout = mp_lock_tb.da, ioctl_index = mp_lock_tb.ix, joystick_0 = mp_lock_tb.j0, joystick_1 = mp_lock_tb.j1; \
assign joystick_l_analog_0 = mp_lock_tb.al, joystick_r_analog_0 = mp_lock_tb.ar, spinner_0 = mp_lock_tb.spin; \
endmodule
`define HB 383
`HPS(hps_io)
`undef HB
`define HB 45
`HPS(up_hps_io)

module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output locked);
assign outclk_0 = mp_lock_tb.c40, outclk_1 = mp_lock_tb.c80, locked = 1;
endmodule
module up_pll(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output outclk_3);
assign outclk_0 = 0, outclk_1 = mp_lock_tb.c40, outclk_2 = 0, outclk_3 = mp_lock_tb.c80;
endmodule

module mp_lock_tb;
reg c40 = 0, c80 = 0, rst = 1, osd = 0;
reg [31:0] st = 0;
reg [24:0] mouse = 0, ad = 0;
reg dl = 0, ul = 0, wr = 0;
reg [7:0] da = 0, ix = 0;
reg [15:0] j0 = 0, j1 = 0, al = 0, ar = 0;
reg [8:0] spin = 0;
bit go = 0;
initial begin
	dut.lock_s = 3'b111;                              // the lock wait shifts the start by three clocks; upstream has none
	#100; go = 1;
	forever begin #6.25 {c40, c80} = 2'b11; #6.25 c80 = 0; #6.25 {c40, c80} = 2'b01; #6.25 c80 = 0; end
end
wire [7:0] r0, g0, b0, r1, g1, b1;
wire hs0, vs0, de0, ce0, hs1, vs1, de1, ce1;
wire [15:0] l0, a0, l1, a1;
emu dut(.CLK_50M(c40), .RESET(rst), .OSD_STATUS(osd), .VGA_R(r0), .VGA_G(g0), .VGA_B(b0), .VGA_HS(hs0), .VGA_VS(vs0), .VGA_DE(de0), .CE_PIXEL(ce0),
	.AUDIO_L(l0), .AUDIO_R(a0), .DDRAM_BUSY(1'b0));
up_emu up(.CLK_50M(c40), .RESET(rst), .OSD_STATUS(osd), .VGA_R(r1), .VGA_G(g1), .VGA_B(b1), .VGA_HS(hs1), .VGA_VS(vs1), .VGA_DE(de1), .CE_PIXEL(ce1),
	.AUDIO_L(l1), .AUDIO_R(a1), .DDRAM_BUSY(1'b0));

localparam N = 15;
string nm [N] = '{"picture", "sync", "scaler input", "DAC", "8088 bus", "8088 strobes", "latches", "6502 bus", "speech latches", "pause and scores",
	"score RAM read", "sprite buffers", "counters", "aim servo", "speech"};
`define PAIR(n, a, b) assign x0[n] = 128'(a), x1[n] = 128'(b)
wire [127:0] x0 [N], x1 [N];
`define B0 dut.mylstar_board
`define B1 up.mylstar_board
`PAIR(0, {`B0.red, `B0.green, `B0.blue}, {`B1.red, `B1.green, `B1.blue});
`PAIR(1, {dut.HBlank, dut.VBlank, dut.HSync, dut.VSync, dut.ce_pix}, {up.HBlank, up.VBlank, up.HSync, up.VSync, up.ce_pix});
`PAIR(2, {r0, g0, b0, hs0, vs0, de0, ce0}, {r1, g1, b1, hs1, vs1, de1, ce1});
`PAIR(3, a0, a1);
`PAIR(14, l0, l1);
`PAIR(4, {`B0.addr, `B0.cpu_dout}, {`B1.addr, `B1.cpu_dout});
`PAIR(5, {`B0.B1.WR_n, `B0.B1.RD_n, `B0.IOM, `B0.nmi_now}, {`B1.WR_nr, `B1.B1.RD_n, `B1.IOM, `B1.nmi});
`PAIR(6, {`B0.A8, `B0.A9, `B0.A10}, {`B1.A8, `B1.A9, `B1.A10});
`PAIR(7, {dut.ma216_board.AB, dut.ma216_board.DBo, dut.ma216_board.WE, dut.ma216_board.irq, dut.ma216_board.U15_D_O},
	{up.ma216_board.AB, up.ma216_board.DBo, up.ma216_board.WE, up.ma216_board.irq, up.ma216_board.U15_D_O});
`PAIR(8, {dut.ma216_board.U7_8, dut.ma216_board.U11_18, dut.ma216_board.inflection_reg, dut.ma216_board.stb, dut.ma216_board.U14_AR},
	{up.ma216_board.U7_8, up.ma216_board.U11_18, up.ma216_board.inflection_reg, up.ma216_board.stb, up.ma216_board.U14_AR});
`PAIR(9, {dut.mad_cpu_paused, dut.hs_pause, dut.hs_access, dut.hs_write, dut.ioctl_upload_req, dut.hi.state, dut.ioctl_din},
	{up.mad_cpu_paused, up.hs_pause, up.hs_access, up.hs_write, up.ioctl_upload_req, up.hi.state, up.ioctl_din});
`PAIR(10, dut.hs_data_from_ram, up.hs_data_from_ram);
`PAIR(11, {`B0.J10_Q, `B0.J11_Q, `B0.H5_Q, `B0.H6_Q, `B0.K1_Q, `B0.K2_Q, `B0.K3_Q}, {`B1.J10_Q, `B1.J11_Q, `B1.H5_Q, `B1.H6_Q, `B1.K1_Q, `B1.K2_Q, `B1.K3_Q});
`PAIR(12, {`B0.K17_Q, `B0.J17_Q, `B0.J16_Q, `B0.D17_Q, `B0.F16_Q, `B0.E16, `B0.G16_Q, `B0.G17_Q, dut.hvgen.hcnt, dut.hvgen.vcnt},
	{`B1.K17_Q, `B1.J17_Q, `B1.J16_Q, `B1.D17_Q, `B1.F16_Q, `B1.E16, `B1.G16_Q, `B1.G17_Q, up.hvgen.hcnt, up.hvgen.vcnt});
`PAIR(13, {dut.mad_dial, dut.mad_pending, dut.mad_angle, dut.IP1710, dut.IP4740, dut.IPA1J2, dut.IPA1J2_Y},
	{up.mad_dial, up.mad_pending, up.mad_angle, up.IP1710, up.IP4740, up.IPA1J2, up.IPA1J2_Y});

longint bad [N], act [N], clocks = 0, first [N];
reg [127:0] was [N];
bit cmp = 0, quiet = 0;
integer restored = 0, saved = 0, frames = 0, lit = 0, wrs = 0;
reg vs_d = 0;
wire [7:0] top = {r0, g0, b0} != 0;
always @(posedge c40) if (go && cmp) begin                    // the values of the whole clock before this edge
	clocks <= clocks + 1;
	for (int i = 0; i < N; i++) begin
		was[i] <= x0[i];
		if (was[i] !== x0[i]) act[i]++;
		if (x0[i] !== x1[i]) begin
			if (bad[i] == 0) begin first[i] = clocks; if (!quiet) $display("first difference: %s, clock %0d (H %0d V %0d): %h, upstream %h", nm[i], clocks, dut.hvgen.hcnt, dut.hvgen.vcnt, x0[i], x1[i]); end
			bad[i]++;
		end
	end
	vs_d <= vs0;
	if (dut.hs_ram_write) restored <= restored + 1;
	if (dut.hs_access & ~dut.hs_write_intent) saved <= saved + 1;
	if (vs_d & ~vs0) frames <= frames + 1;
	if (ce0 && de0 && top != 0) lit <= lit + 1;
end

// +trace: the first bus cycles, for finding out why a program does not run
integer tr = 0, trf = 0;
initial void'($value$plusargs("tracefrom=%d", trf));
reg trw = 1, trr = 1;
reg [7:0] din_d;
always @(posedge c40) if (!rst) begin
	trw <= `B0.B1.WR_n; trr <= `B0.B1.RD_n; din_d <= `B0.cpu_din;
	if (tr < 400 && frames >= trf && $test$plusargs("trace") && ((trw & ~`B0.B1.WR_n) | (~trr & `B0.B1.RD_n))) begin
		tr++; $display("%s %h din %h dout %h", trr ? "WR" : "RD", `B0.addr, din_d, `B0.cpu_dout); end
end

string dir = ".";
integer mod = 2, want = 3, pausing = 0;
reg [31:0] opt = 0;
task clk(input integer n); repeat (n) @(negedge c40); endtask
task send(input [7:0] index, input string f, input integer len);
	integer fd, c;
	begin
		fd = (f == "") ? 0 : $fopen({dir, "/", f}, "rb");
		ix = index; clk(4); dl = 1; clk(20);
		for (int i = 0; i < len; i++) begin
			c = (f == "") ? (index == 1 ? mod : 32'h5A + i * 37) : $fgetc(fd);
			ad = i; da = c[7:0]; wr = 1; clk(1); wr = 0; clk(4); wrs++;
		end
		dl = 0; clk(20);
		if (f != "") $fclose(fd);
	end
endtask
task mem(input string what, input integer n, input integer diff);
	begin $display("%-28s %0d of %0d bytes differ", what, diff, n); if (diff != 0) memd++; end
endtask
integer memd = 0, d;
initial begin
	void'($value$plusargs("dir=%s", dir)); void'($value$plusargs("mod=%d", mod)); void'($value$plusargs("frames=%d", want));
	void'($value$plusargs("st=%h", opt)); pausing = $test$plusargs("pause");
	st = opt;
	clk(40);
	send(1, "", 1);
	send(0, "rom.bin", 32'h1D000);
	send(254, "", 8);
	if (mod == 2) begin send(3, "hs.bin", 24); send(4, "dump.bin", 4096); end
	// every ROM byte is where upstream has it
	d = 0; for (int i = 0; i < 8192; i++) d += (`B0.C11_12.memory[i] !== `B1.C11_12.memory[i]) + (`B0.C12_13.memory[i] !== `B1.C12_13.memory[i]) +
		(`B0.C13_14.memory[i] !== `B1.C13_14.memory[i]) + (`B0.C14_15.memory[i] !== `B1.C14_15.memory[i]) + (`B0.C16.memory[i] !== `B1.C16.memory[i]) +
		(`B0.E11_12.memory[i] !== `B1.E11_12.memory[i]);
	for (int i = 0; i < 16384; i++) d += (`B0.K4.memory[i] !== `B1.K4.memory[i]) + (`B0.K5.memory[i] !== `B1.K5.memory[i]) +
		(`B0.K6.memory[i] !== `B1.K6.memory[i]) + (`B0.K7_8.memory[i] !== `B1.K7_8.memory[i]);
	for (int i = 0; i < 2048; i++) d += (dut.ma216_board.U5.memory[i] !== up.ma216_board.U5.memory[i]) + (dut.ma216_board.U6.memory[i] !== up.ma216_board.U6.memory[i]);
	mem("ROMs after the download", 32'h1D000, d);
	if (`B0.C11_12.memory[0] !== 8'hFA) begin memd++; $display("BAD: the program is not at E000"); end
	// the reset ends just after a VSync: an NMI before the program has set its vector would send it astray, on a board too
	@(negedge `B1.VSync); clk(100); rst = 0; clk(200); cmp = 1;
	while (frames < want) begin
		clk(20000 + $urandom_range(9999));
		j0 = $urandom; j1 = $urandom; al = $urandom; ar = $urandom; spin = $urandom; j0[8] = pausing != 0 && $urandom_range(3) == 0;
		mouse = {~mouse[24], 24'($urandom)};
		if ($urandom_range(15) == 0) osd = ~osd;
		if (mod == 2 && $urandom_range(9) == 0) begin ix = 4; ul = 1; ad = $urandom_range(4095); clk(50); ul = 0; end
	end
	d = 0; for (int i = 0; i < 2048; i++) d += (`B0.C5.mem.memory[i] !== `B1.C5.memory[i]) + (`B0.C6.mem.memory[i] !== `B1.C6.memory[i]) +
		(`B0.C7.mem.memory[i] !== `B1.C7.memory[i]) + (`B0.C10_11.mem.memory[i] !== `B1.C10_11.memory[i]);
	mem("work RAM", 8192, d);
	d = 0; for (int i = 0; i < 1024; i++) d += (`B0.E7.memory[i] !== `B1.E7.memory[i]) + (`B0.E10_11.memory[i] !== `B1.E10_11.memory[i]) +
		(`B0.E1_2.memory[i] !== `B1.E1_2.memory[i]) + (`B0.E2_3.memory[i] !== `B1.E2_3.memory[i]) + (`B0.E4.memory[i] !== `B1.E4.memory[i]);
	mem("tile and sprite RAM", 5120, d);
	d = 0; for (int i = 0; i < 4096; i++) d += (dut.hi.hiscore_data.ram.mem[i] !== up.hi.hiscore_data.ram[i]);
	mem("saved scores", 4096, d);
	d = 0;
	for (int i = 0; i < N; i++) begin
		$display("%-18s changed %0d times, differs in %0d clocks", nm[i], act[i], bad[i]);
		if (bad[i] != 0) d++;
		if (act[i] == 0 && i != 14 && !(mod != 2 && (i == 9 || i == 13)) ) begin d++; $display("BAD: %s never moved", nm[i]); end
	end
	$display("%0d frames, %0d clocks, %0d bytes loaded, %0d lit pixels, scores: %0d clocks of restoring, %0d of reading", frames, clocks, wrs, lit, restored, saved);
	if (mod == 2 && (restored == 0 || saved == 0)) begin d++; $display("BAD: the scores were not restored and read"); end
	$display("%s: mp_lock, mod %0d", (d == 0 && memd == 0 && lit > 1000) ? "PASS" : "FAIL", mod);
	$finish;
end
endmodule
