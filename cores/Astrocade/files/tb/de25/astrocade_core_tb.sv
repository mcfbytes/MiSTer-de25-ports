// SPDX-License-Identifier: GPL-3.0-or-later
// BALLY on an 84-byte program that mixes magic writes, stack writes, read-backs and collision reads while the picture is
// fetched. Every change of its pins goes to the file +o=FILE; tb/de25/astrocade_core.sh compares the files.
`timescale 1ns/1ps

module tb;
reg clk = 0;
always #34.92 clk = ~clk;
reg reset = 1;
reg [1:0] ct = 0;
always @(posedge clk or posedge reset) if (reset) ct <= 0; else ct <= ct + 2'd1;

reg [7:0] prog [0:8191];
integer i, f, n = 300000, wr = 0, lit = 0;
reg [2047:0] name;
initial begin
	for (i = 0; i < 8192; i = i + 1) prog[i] = 0;
	{prog[0], prog[1], prog[2], prog[3]}      = 32'hF3_31_F0_4F;  // di; ld sp,4FF0
	{prog[4], prog[5], prog[6]}               = 24'hAF_D3_08;     // xor a; out (8),a: low resolution
	{prog[7], prog[8], prog[9], prog[10]}     = 32'h3E_C8_D3_0A;  // out (0A),C8: 100 lines
	{prog[11], prog[12], prog[13], prog[14]}  = 32'h3E_14_D3_09;  // out (9),14: left colours to the middle, then right
	{prog[15], prog[16], prog[17], prog[18]}  = 32'h3E_1B_D3_19;  // out (19),1B: the expander's colours
	for (i = 0; i < 8; i = i + 1)                                 // out (i): eight colours that differ, none black
		{prog[19+i*4], prog[20+i*4], prog[21+i*4], prog[22+i*4]} = {8'h3E, 8'h07 + 8'h1D * i[7:0], 8'hD3, i[7:0]};
	{prog[51], prog[52]}                      = 16'h16_00;        // ld d,0
	{prog[53], prog[54], prog[55]}            = 24'h7A_D3_0C;     // 35: ld a,d; out (0C),a: the magic mode
	{prog[56], prog[57], prog[58]}            = 24'h21_00_00;     // ld hl,0
	{prog[59], prog[60]}                      = 16'h06_40;        // ld b,40
	{prog[61], prog[62], prog[63], prog[64]}  = 32'h78_AA_77_E5;  // 3D: ld a,b; xor d; ld (hl),a; push hl
	{prog[65], prog[66], prog[67], prog[68]}  = 32'hCB_F4_7E_86;  // set 6,h; ld a,(hl); add a,(hl)
	{prog[69], prog[70], prog[71]}            = 24'h77_CB_B4;     // ld (hl),a; res 6,h
	{prog[72], prog[73], prog[74], prog[75]}  = 32'hE1_23_DB_08;  // pop hl; inc hl; in a,(8): the collisions
	{prog[76], prog[77], prog[78], prog[79]}  = 32'hD3_00_10_ED;  // out (0),a; djnz 3D
	{prog[80], prog[81], prog[82], prog[83]}  = 32'h14_C3_35_00;  // inc d; jp 35
	if (!$value$plusargs("o=%s", name)) name = "trace";
	if (!$value$plusargs("n=%d", n)) n = 300000;
	f = $fopen(name, "w");
	#2000 reset = 0;
end

wire [12:0] ba;
reg   [7:0] bd;
always @(posedge clk) bd <= prog[ba];

wire  [7:0] audio, col, xd;
wire  [3:0] r, g, b, pot;
wire [15:0] xa;
wire        hs, vs, bcs, m1, mreq, iorq, xwr, xrd;
BALLY dut(.O_AUDIO(audio), .O_VIDEO_R(r), .O_VIDEO_G(g), .O_VIDEO_B(b), .O_CE_PIX(), .O_HBLANK_V(), .O_VBLANK_V(),
	.O_HSYNC(hs), .O_VSYNC(vs), .O_COMP_SYNC_L(), .O_FPSYNC(), .O_CAS_ADDR(), .O_CAS_DATA(), .I_CAS_DATA(8'hFF), .O_CAS_CS_L(),
	.O_BIOS_ADDR(ba), .O_BIOS_CS_L(bcs), .I_BIOS_DATA(bd), .O_EXP_ADDR(xa), .O_EXP_DATA(xd), .I_EXP_DATA(8'hFF), .I_EXP_OE_L(1'b1),
	.O_EXP_M1_L(m1), .O_EXP_MREQ_L(mreq), .O_EXP_IORQ_L(iorq), .O_EXP_WR_L(xwr), .O_EXP_RD_L(xrd),
	.O_SWITCH_COL(col), .I_SWITCH_ROW(8'h00), .O_POT(pot), .I_POT(8'hFF), .I_RESET_L(~reset), .ENA(ct[0]), .CLK(clk));

wire [56:0] now = {audio, r, g, b, hs, vs, xa, xd, m1, mreq, iorq, xwr, xrd, bcs, col[0]};
reg  [56:0] was = 0;
reg         xwr_q = 1;
integer     c = 0;
always @(negedge clk) if (!reset) begin
	c = c + 1;
	if (now !== was) begin $fdisplay(f, "%0d %b", c, now); was = now; end
	if (xwr_q && !xwr && !mreq) wr = wr + 1;
	xwr_q = xwr;
	if ({r, g, b} != 0) lit = lit + 1;
	if (c == n) begin
		$fclose(f);
		if (^{r, g, b, hs, vs, xa, m1, mreq} === 1'bx) $display("FAIL the picture or the CPU is undefined at the end");
		else $display("DONE %0d clocks, %0d memory writes, %0d lit samples", c, wr, lit);
		$finish;
	end
end
endmodule
