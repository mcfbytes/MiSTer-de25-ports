// SPDX-License-Identifier: GPL-3.0-or-later
// The core as MadPlanets_DE25 builds it (emu, the real hps_io, the project's macros), started the way Main starts it over
// HPS_BUS: the menu text is read, the options are set, the MRA's files are sent, then the program draws. Pads, DIP switches,
// pause, the score file and the rotated picture's DDR writes are looked at from outside. The ROM set is mp_prog.py's.
`timescale 1ns/1ps
module de25_pll_core(input refclk, input rst, output outclk_0, output outclk_1, output locked);
assign outclk_0 = mp_boot_tb.c40, outclk_1 = mp_boot_tb.c80, locked = mp_boot_tb.lock;
endmodule
`define SCORES dut.hi.hiscore_data.ram.mem
module mp_boot_tb;
reg c40 = 0, c80 = 0, lock = 0, rst = 1;
initial begin #200; forever begin #6.25 {c40, c80} = 2'b11; #6.25 c80 = 0; #6.25 {c40, c80} = 2'b01; #6.25 c80 = 0; end end
wire [383:0] bus;
reg [15:0] din = 0; reg stb = 0, ion = 0, fpn = 0;
assign bus[31:16] = din, bus[33] = stb, bus[34] = ion, bus[35] = fpn, bus[45:38] = 0, bus[94:46] = 0;
wire [7:0] r, g, b, be, bc;
wire hs, vs, de, ce, we, rd, fben;
wire [15:0] l, a, q = bus[15:0];
wire [28:0] ad; wire [63:0] dd;
emu dut(.CLK_50M(c40), .RESET(rst), .HPS_BUS(bus), .OSD_STATUS(1'b0), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de),
	.CE_PIXEL(ce), .AUDIO_L(l), .AUDIO_R(a), .FB_EN(fben), .FB_VBL(1'b0), .FB_LL(1'b0), .DDRAM_BUSY(1'b0), .DDRAM_BURSTCNT(bc), .DDRAM_ADDR(ad),
	.DDRAM_DIN(dd), .DDRAM_BE(be), .DDRAM_WE(we), .DDRAM_RD(rd), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0));

integer bad = 0, frames = 0, lines = 0, lit = 0, dots = 0, wrs = 0, off = 0, snd = 0;
reg vd = 0, hd = 0; reg [15:0] ld = 0;
always @(posedge c40) begin
	vd <= vs; hd <= hs; ld <= a;
	if (vd & ~vs) frames <= frames + 1;
	if (hd & ~hs) lines <= lines + 1;
	if (ce & de) begin dots <= dots + 1; if ({r, g, b} != 0) lit <= lit + 1; end
	if (we) begin wrs <= wrs + 1; if (ad < 29'h4800000 || ad >= 29'h4C00000) off <= off + 1; if (off == 0 && wrs == 0) $display("     first DDR word %h", ad); end
	if (a != ld) snd <= snd + 1;
end
task ck(input string what, input bit ok); begin $display("%s %s", ok ? "ok  " : "FAIL", what); if (!ok) bad++; end endtask
task clk(input integer n); repeat (n) @(negedge c40); endtask
task w(input [15:0] v); begin din = v; stb = 1; clk(1); stb = 0; clk(3); end endtask
task uio(input [15:0] op, input [15:0] v); begin ion = 1; clk(2); w(op); w(v); ion = 0; clk(3); end endtask
task fio(input [15:0] op, input [15:0] v); begin fpn = 1; clk(2); w(op); w(v); fpn = 0; clk(3); end endtask
task send(input [7:0] index, input string f, input integer len, input integer v);
	integer fd;
	begin
		fd = (f == "") ? 0 : $fopen(f, "rb");
		fio(16'h55, index); fio(16'h53, 16'hFF);
		fpn = 1; clk(2); w(16'h54);
		for (int i = 0; i < len; i++) w((f == "") ? 16'(v) : 16'($fgetc(fd)));
		fpn = 0; clk(3); fio(16'h53, 0); clk(20);
		if (f != "") $fclose(fd);
	end
endtask
// Mad Planets' pad bits and what they set in {IP1710, IP4740}; 8000 is the idle test switch
typedef struct packed { bit [3:0] b; bit [15:0] v; } pad_t;
localparam pad_t PAD [9] = '{'{0, 'h0002}, '{1, 'h0008}, '{2, 'h0004}, '{3, 'h0001}, '{4, 'h0010}, '{5, 'h0020}, '{6, 'h0040}, '{7, 'h0100}, '{9, 'h4000}};
string s; reg [7:0] rom [0:118783], got [0:4095]; integer fd, n;
initial begin
	fd = $fopen("rom.bin", "rb"); n = $fread(rom, fd); $fclose(fd);
	clk(50); lock = 1; clk(20);
	ion = 1; clk(2); w(16'h14); s = "";
	for (int i = 0; i < 20; i++) begin w(0); s = {s, string'(q[7:0])}; end
	ion = 0; clk(3);
	ck({"the menu text starts with the set's name: ", s}, s.substr(0, 18) == "MadPlanetsTwinStick");
	uio(16'h1E, 16'h0000);                              // the options, all at their first setting
	send(1, "", 1, 2); ck("index 1 sets the game", dut.mod == 2);
	send(0, "rom.bin", 118784, 0);
	n = 0; for (int i = 0; i < 8192; i++) n += (dut.mylstar_board.C11_12.memory[i] !== rom[32'h2000 + i]) + (dut.mylstar_board.C16.memory[i] !== rom[32'hA000 + i]);
	for (int i = 0; i < 16384; i++) n += (dut.mylstar_board.K4.memory[i] !== rom[32'hC000 + i]) + (dut.mylstar_board.K7_8.memory[i] !== rom[32'h18000 + i]);
	for (int i = 0; i < 2048; i++) n += dut.ma216_board.U6.memory[i] !== rom[32'h1C800 + i];
	ck("index 0 fills the ROMs", n == 0);
	send(254, "", 1, 8'hA6); ck("index 254 sets the DIP switches", dut.sw[0] == 8'hA6);
	send(3, "hs.bin", 24, 0); send(4, "dump.bin", 4096, 0);
	@(negedge dut.mylstar_board.VSync); clk(100); rst = 0;
	n = frames; while (frames < n + 5) clk(1000);
	ck($sformatf("video: %0d lines, %0d dots shown, %0d lit", lines, dots, lit), lines > 1200 && lit > 100000);
	ck("the program ran", dut.mylstar_board.C5.mem.memory[32'h100] != 0);
	ck($sformatf("sound: %0d changes", snd), snd > 100);
	ck($sformatf("the rotated picture: %0d DDR writes, %0d outside its buffers, scaler told: %b", wrs, off, fben), wrs > 50000 && off == 0 && fben === 1'b1);
	// a pad: each button alone moves its own bit of the board's two input ports, and nothing else (+nopad: must fail)
	n = 0;
	for (int i = 0; i < 9; i++) begin
		if (!$test$plusargs("nopad")) uio(16'h02, 16'(1) << PAD[i].b);
		clk(200); if ({dut.IP1710, dut.IP4740} !== (16'h8000 | PAD[i].v)) begin n++; $display("     pad bit %0d: inputs %h %h", PAD[i].b, dut.IP1710, dut.IP4740); end
	end
	uio(16'h02, 16'h0000); clk(200); n += {dut.IP1710, dut.IP4740} !== 16'h8000;
	ck($sformatf("the pad reaches the inputs, %0d of 10 states wrong", n), n == 0);
	// the score file, read back as Main reads it: the pause, then 4096 bytes
	fio(16'h55, 4); fio(16'h53, 16'hAA); clk(2000);
	fpn = 1; clk(2); w(16'h54);
	for (int i = 0; i < 4096; i++) begin w(0); clk(4); got[i] = q[7:0]; end
	fpn = 0; clk(3); fio(16'h53, 0);
	n = 0; for (int i = 0; i < 4096; i++) n += got[i] !== `SCORES[i];
	ck($sformatf("the score file reads back, %0d bytes wrong", n), n == 0);
	$display("%s: mp_boot", bad == 0 ? "PASS" : "FAIL"); $finish;
end
endmodule
