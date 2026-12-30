// SPDX-License-Identifier: GPL-3.0-or-later
// The two CPUs' programs for tb/de25/snk_emu_tb.sv, written here in machine code on this core's memory maps (rtl/chip_select.v, TIMESOLD)
task automatic io(input [7:0] port, input [7:0] v); z({8'h3E, v, 8'hD3, port}, 4); endtask                            // LD A,v  OUT (port),A
task automatic opn(input [7:0] rg, input [7:0] v); io(8'h0C, rg); io(8'h0D, v); endtask
task automatic opll(input [7:0] rg, input [7:0] v); io(8'h0A, rg); io(8'h0B, v); endtask
task automatic program_; int t;
	pc = 0; l(32'h00040FF0); l(32'h400); for (int i = 2; i < 64; i++) l(i >= 25 && i <= 27 ? 32'h300 : 32'h340);
	pc = 'h300; a(16'h52B9, 32'h040810); w(16'h4E73);                                       // levels 1 to 3: the frame, the MCU's timer
	pc = 'h340; a(16'h52B9, 32'h040840); w(16'h4E73);                                       // any other: counted, none may come
	pc = 'h400; w(16'h46FC); w(16'h2700); a(16'h203C, 32'h3A7C5E11);
	a(16'h41F9, 32'h200000); w(16'h323C); w(16'h1FFF); t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); w(16'hEF98); br(16'h51C9, t);   // sprites
	a(16'h41F9, 32'h100000); w(16'h323C); w(16'h03FF); t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); w(16'hEF98); br(16'h51C9, t);   // text
	a(16'h41F9, 32'h400000); w(16'h323C); w(16'h03FF); t = pc; w(16'h20C0); a(16'h0680, 32'h12573691); w(16'hEF98); br(16'h51C9, t);   // palette
	for (int c = 0; c < 32; c++) for (int g = 1; g < 4; g++) begin mw(c < 10 ? 16'(11 * c + 3 * g) : 16'h0090, 32'h200000 + 128 * c + 4 * g); mw(16'((c * 'h3123 + g * 'h777) & 'h7FFF), 32'h200002 + 128 * c + 4 * g); end
	mb(8'h00, 32'h204101); mb(8'h0C, 32'h2041BF); mw(16'h0000, 32'h040030); mw(16'h0000, 32'h040032); mb(8'h02, 32'h04003C); mb(8'h09, 32'h04003D);   // the score table's marks
	w(16'h46FC); w(16'h2000);
	t = pc; a(16'h52B9, 32'h040800);
	a(16'h0684, 32'h1236); a(16'h0284, 32'h3FFFE); w(16'h2244); w(16'hD651); a(16'hD3FC, 32'h800000); w(16'hD651); a(16'h33C3, 32'h040808);   // both program ROMs
	a(16'h0685, 32'h2346); a(16'h0285, 32'h3FFE); w(16'h2045); a(16'hD1FC, 32'h200000); w(16'h3083); w(16'hD650);   // sprite RAM, there and back
	a(16'h33C3, 32'h100200); a(16'hD679, 32'h100200); a(16'h33C3, 32'h400040); a(16'hD679, 32'h400040);
	a(16'hD679, 32'h080000); a(16'hD679, 32'h0C0000); a(16'hD679, 32'h0C8000); a(16'hD679, 32'h0D0000);
	a(16'hD679, 32'h300000); a(16'hD679, 32'h300044); a(16'hD679, 32'h300052); a(16'hD679, 32'h3001FC); a(16'hD679, 32'h3001FE); a(16'hD679, 32'h300100);   // the MCU: it writes work RAM
	a(16'hD679, 32'h040000); a(16'hD679, 32'h040044); a(16'hD679, 32'h0401FC); a(16'hD679, 32'h0401FE);
	w(16'h33F9); l(32'h0401FE); l(32'h040824);                                              // the MCU's answer, its number
	a(16'h13C3, 32'h080001);                                                                // a command to the sound CPU
	a(16'h13C3, 32'h0C0041); a(16'h13C3, 32'h0C0029); a(16'h13C3, 32'h0C0009);              // the text's bank
	w(16'h33F9); l(32'h204112); l(32'h040826); a(16'hD679, 32'h04003C); a(16'hD679, 32'h040030);   // the restored scores
	mw(16'h0305, 32'h040016); a(16'h13C3, 32'h040F01);                                      // the aim's answer, bytes
	br(16'h6000, t);
	// the sound CPU: a non-maskable interrupt every second line, banked ROM with waits, both FM chips, the DAC
	pc = 'h80000; z(48'h31F087_C30001, 6);
	pc = 'h80066; z(64'hF5_3A0080_3C_3200, 8); z(56'h80_D308_F1_ED45, 6);
	pc = 'h80100;
	opn(8'h07, 8'h38); opn(8'h08, 8'h0F); opn(8'h00, 8'h40); opn(8'h01, 8'h01); opn(8'h0E, 8'h00);
	for (int o = 0; o < 16; o += 4) begin opn(8'(8'h30 + o), 8'h01); opn(8'(8'h40 + o), 8'h08); opn(8'(8'h50 + o), 8'h1F); opn(8'(8'h60 + o), 8'h05); opn(8'(8'h70 + o), 8'h02); opn(8'(8'h80 + o), 8'h11); end
	opn(8'hA4, 8'h22); opn(8'hA0, 8'h69); opn(8'hB0, 8'h07); opn(8'h28, 8'hF0);
	opll(8'h30, 8'h10); opll(8'h10, 8'h80); opll(8'h20, 8'h15);
	z(24'h2100C1, 3); t = pc - 'h80000;
	z(64'hDB00_E61F_D30E_7E_47, 8); z(64'h7DE6BF6F_3A0081_80, 8); z(64'h320081_D308_23_7C_F6, 8); z(40'hC0_67_D300_00, 5); z({8'hC3, t[7:0], t[15:8]}, 3);
endtask
// the score entry (rtl's four blocks as the released MRA has them, with a short wait) and a score file of 197 bytes
task automatic game_loads;
	for (int i = 0; i < 48; i++) file[i] = 0;
	file[3] = 8'h40; file[5] = 8'hff; file[7] = 2; file[9] = 2; file[11] = 1; file[13] = 8'h11; file[14] = 4;
	{file[17], file[18], file[19], file[20], file[21], file[22], file[23]} = 56'h204101_00BF_000C;
	{file[25], file[26], file[27], file[28], file[29], file[30], file[31]} = 56'h040030_0004_0000;
	{file[33], file[34], file[35], file[36], file[37], file[38], file[39]} = 56'h04003C_0001_0202;
	{file[41], file[42], file[43], file[44], file[45], file[46], file[47]} = 56'h04003D_0001_0909;
	load(8'd3, 48);
	for (int i = 0; i < 197; i++) file[i] = 8'(i * 7 + 3);
	load(8'd4, 197);
endtask
task automatic game_checks;
	if (!emu.hs_configured) fail("the score entry");
	if (shared['h13] != {8'(17 * 7 + 3), 8'(18 * 7 + 3)}) fail("the saved scores in sprite RAM, read by the CPU");
	if (shared['h12] != 16'h0012) fail("the MCU's number in work RAM");
	if (banks < 100) fail("the sound CPU does not run");
	if (both != 0) fail("two writers of work RAM in one clock");
endtask
// de25/rtl/snk_ram_a5.sv's RAM with two writers rests on this
int unsigned both = 0, banks = 0; reg [4:0] bank_q = 0;
always @(posedge emu.clk_sys) begin bank_q <= emu.z80_bank; if (bank_q != emu.z80_bank) banks <= banks + 1; end
`ifdef MISTER_DE25
always @(posedge emu.clk_sys) if ((emu.ram8kx8_H.wea && emu.ram8kx8_H.wren_b) || (emu.ram8kx8_L.wea && emu.ram8kx8_L.wren_b)) both <= both + 1;
`endif
// the ROMs that lie in block RAM: written by hand when only a part of the image is sent, looked at after a whole one
task automatic game_poke;
	for (int i = 0; i < 32768; i++) begin emu.z80_rom.mem[i] = img['h80000 + i]; emu.z80_rom_bank2.mem[i] = img['h88000 + i]; end
	for (int i = 0; i < 65536; i++) emu.fg_rom.mem[i] = img['h100000 + i];
endtask
task automatic game_rom_check;
	for (int i = 0; i < 32768; i++) if (emu.z80_rom.mem[i] !== img['h80000 + i] || emu.z80_rom_bank2.mem[i] !== img['h88000 + i]) fail("a byte of the sound CPU's ROM");
	for (int i = 0; i < 65536; i++) if (emu.fg_rom.mem[i] !== img['h100000 + i]) fail("a byte of the text's ROM");
endtask
