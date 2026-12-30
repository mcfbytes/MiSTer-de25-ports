// SPDX-License-Identifier: GPL-3.0-or-later
// The two CPUs' programs for tb/de25/snk_emu_tb.sv, written here in machine code on this core's memory maps (rtl/chip_select.v, pcb 0)
task automatic opl(input [7:0] rg, input [7:0] v); z({8'h3E, rg, 16'hD300, 8'h3E, v, 16'hD320}, 8); endtask           // LD A,rg  OUT (0),A  LD A,v  OUT (20),A
task automatic program_; int t;
	pc = 0; l(32'h00043FF0); l(32'h400); for (int i = 2; i < 64; i++) l(i == 25 ? 32'h300 : 32'h340);
	pc = 'h300; a(16'h52B9, 32'h042010); w(16'h4E73);                                       // level 1: the frame
	pc = 'h340; a(16'h52B9, 32'h042040); w(16'h4E73);                                       // any other: counted, none may come
	pc = 'h400; w(16'h46FC); w(16'h2700); a(16'h203C, 32'h3A7C5E11);
	a(16'h41F9, 32'h100000); w(16'h323C); w(16'h1FFF); t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); w(16'hEF98); br(16'h51C9, t);   // sprites
	a(16'h41F9, 32'h200000); w(16'h323C); w(16'h03FF); t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); w(16'hEF98); br(16'h51C9, t);   // text
	a(16'h41F9, 32'h400000); w(16'h323C); w(16'h03FF); t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); w(16'hEF98); br(16'h51C9, t);   // palette
	for (int c = 0; c < 8; c++) for (int g = 1; g < 4; g++) begin mw(16'(2 * c), 32'h100000 + 512 * c + 4 * g); mw(16'(c * 'h3123 + g * 'h777), 32'h100002 + 512 * c + 4 * g); end
	mb(8'h11, 32'h042100); mb(8'h22, 32'h04214F); mb(8'h33, 32'h042200); mb(8'h44, 32'h042202);   // the score table's marks
	w(16'h46FC); w(16'h2000);
	t = pc; a(16'h52B9, 32'h042000);
	a(16'h0684, 32'h1236); a(16'h0284, 32'h3FFFE); w(16'h2244); w(16'hD651); a(16'hD3FC, 32'h300000); w(16'hD651); a(16'h33C3, 32'h042008);   // both program ROMs
	a(16'h0685, 32'h2346); a(16'h0285, 32'h7FFE); w(16'h2045); a(16'hD1FC, 32'h100000); w(16'h3083); w(16'hD650);   // sprite RAM, there and back
	a(16'h33C3, 32'h200200); a(16'hD679, 32'h200200); a(16'h33C3, 32'h400040); a(16'hD679, 32'h400040);
	a(16'hD679, 32'h080000); a(16'hD679, 32'h080002); a(16'hD679, 32'h080004); a(16'hD679, 32'h0C0000); a(16'hD679, 32'h0C8000); a(16'hD679, 32'h0D0000);
	a(16'hD679, 32'h0F0000); a(16'hD679, 32'h0F0008);
	w(16'h33F9); l(32'h0F8000); l(32'h042024);                                              // the sound CPU's answer
	a(16'h13C3, 32'h080001);                                                                // a command to it
	a(16'h3C39, 32'h042002); w(16'h0246); w(16'h0008); a(16'h33C6, 32'h0C0000);             // the screen turned over every 8 rounds
	w(16'h33F9); l(32'h042110); l(32'h042026); a(16'hD679, 32'h042200);                     // the restored scores
	a(16'h13C3, 32'h04004D); mb(8'h03, 32'h04004D); a(16'h13C3, 32'h043001);                // the aim's answer, bytes
	br(16'h6000, t);
	// the sound CPU: timer interrupts, the command into the uPD7759, a note, RAM
	pc = 'h80000; z(56'h31F0F7_ED56_C300, 7); z(8'h01, 1);
	pc = 'h80038; z(64'hF5_DB00_3E04_D300_3E, 8); z(24'h80_D320, 3); z(56'h3A01F0_3C_3201F0, 7); z(24'hF1FBC9, 3);
	pc = 'h80066; z(64'hF5_3A00F8_D340_3202, 8); z(56'hF0_D340_F1_ED45, 6);
	pc = 'h80100; z(16'hD380, 2);
	opl(8'h20, 8'h01); opl(8'h40, 8'h08); opl(8'h60, 8'hF0); opl(8'h80, 8'h00); opl(8'h23, 8'h01); opl(8'h43, 8'h00); opl(8'h63, 8'hF0); opl(8'h83, 8'h00);
	opl(8'hC0, 8'h0E); opl(8'hA0, 8'h98); opl(8'hB0, 8'h31); opl(8'h02, 8'hF0); opl(8'h04, 8'h01);
	z(32'hFB_2100F1, 4); t = pc - 'h80000;
	z(64'h7E3C77237CE603F6, 8); z(16'hF067, 2); z(48'h3A01F0_3200F8, 6); z({8'hC3, t[7:0], t[15:8]}, 3);
	pc = 'hA0000; z(40'h7F5AA56955, 5); for (int i = 0; i < 128; i++) begin img[pc] = 8'(i >> 2); pc++; img[pc] = 8'(i * 64); pc++; end   // the samples' table
endtask
// the score entry (two blocks of work RAM: 80 bytes at 042100, 3 at 042200) and a score file of 83 bytes
task automatic game_loads;
	for (int i = 0; i < 48; i++) file[i] = 0;
	file[3] = 8'h40; file[5] = 8'hff; file[7] = 2; file[9] = 2; file[11] = 1; file[13] = 8'h11; file[14] = 4;
	{file[17], file[18], file[19], file[20], file[21], file[22], file[23]} = 56'h042100_0050_1122;
	{file[25], file[26], file[27], file[28], file[29], file[30], file[31]} = 56'h042200_0003_3344;
	load(8'd3, 32);
	for (int i = 0; i < 83; i++) file[i] = 8'(i * 7 + 3);
	load(8'd4, 83);
endtask
task automatic game_checks;
	if (!emu.hs_configured) fail("the score entry");
	if (shared['h13] != {8'(16 * 7 + 3), 8'(17 * 7 + 3)}) fail("the saved scores in work RAM, read by the CPU");
	if (both != 0) fail("two writers of work RAM in one clock");
endtask
// de25/rtl/snk_ram_a5.sv's RAM with two writers rests on this
int unsigned both = 0;
`ifdef MISTER_DE25
always @(posedge emu.clk_sys) if ((emu.ram8kx8_H.wea && emu.ram8kx8_H.wren_b) || (emu.ram8kx8_L.wea && emu.ram8kx8_L.wren_b)) both <= both + 1;
`endif
// the ROMs that lie in block RAM: written by hand when only a part of the image is sent, looked at after a whole one
task automatic game_poke;
	for (int i = 0; i < 65536; i++) emu.z80_rom.mem[i] = img['h80000 + i];
	for (int i = 0; i < 32768; i++) begin emu.fg_rom_h.mem[i] = img['hC0000 + 2*i]; emu.fg_rom_l.mem[i] = img['hC0001 + 2*i]; end
endtask
task automatic game_rom_check;
	for (int i = 0; i < 65536; i++) if (emu.z80_rom.mem[i] !== img['h80000 + i]) fail("a byte of the sound CPU's ROM");
	for (int i = 0; i < 32768; i++) if (emu.fg_rom_h.mem[i] !== img['hC0000 + 2*i] || emu.fg_rom_l.mem[i] !== img['hC0001 + 2*i]) fail("a word of the text's ROM");
endtask
