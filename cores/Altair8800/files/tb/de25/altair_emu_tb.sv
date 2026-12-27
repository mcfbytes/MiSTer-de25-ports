// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core (`emu`, this board's text) with a stand-in for hps_io and the PLL: the keyboard moves the panel's switches,
// the switches run the machine, the machine lights the LEDs. Covers what the two lockstep benches leave out: the clocks'
// crossings, the PLL's lock, ON/OFF from the panel, the program file from the 20 MHz side, "Enable TurnMon", the terminal.
//   +dir=DIR   altair_prog.py's programs
`timescale 1ns/1ps
module hps_io #(parameter CONF_STR = "", PS2DIV = 0, WIDE = 0, VDNUM = 1, BLKSZ = 2, PS2WE = 0, STRLEN = 0) (
	input clk_sys, inout [383:0] HPS_BUS, inout [35:0] EXT_BUS, inout [21:0] gamma_bus, output forced_scandoubler, output [1:0] buttons,
	output [127:0] status, input [15:0] status_menumask, output [10:0] ps2_key, output ioctl_download, output [15:0] ioctl_index,
	output ioctl_wr, output [26:0] ioctl_addr, output [7:0] ioctl_dout, input ioctl_wait, output img_mounted, output [63:0] img_size
);
reg [127:0] st = 0;
reg  [10:0] key = 0;
reg         dl = 0, wr = 0;
reg  [26:0] ad = 0;
reg   [7:0] da = 0;
assign {forced_scandoubler, buttons, ioctl_index, img_mounted, img_size} = '0;
assign status = st, ps2_key = key, ioctl_download = dl, ioctl_wr = wr, ioctl_addr = ad, ioctl_dout = da;
endmodule

module de25_pll_core(input wire refclk, input wire rst, output reg outclk_0, output reg outclk_1, output reg locked);
initial {outclk_0, outclk_1, locked} = 0;
initial begin wait (!rst); #20000; fork forever #25 outclk_0 = ~outclk_0; forever #10 outclk_1 = ~outclk_1; join_none #3000 locked = 1; end
endmodule

module altair_emu_tb;
reg clk = 0, rst = 1, rx = 1;
always #10 clk = ~clk;
wire tx, ck, de, vs, hs;
wire [7:0] r, g, b;
emu dut (.CLK_50M(clk), .RESET(rst), .UART_RXD(rx), .UART_TXD(tx), .CLK_VIDEO(ck), .VGA_DE(de), .VGA_VS(vs), .VGA_HS(hs), .VGA_R(r), .VGA_G(g), .VGA_B(b));

integer bad = 0, frames = 0, px = 0, lines = 0, lastpx = 0, lastlines = 0;
reg de_d = 0, vs_d = 0;
always @(posedge ck) begin
	de_d <= de; vs_d <= vs;
	if (de) px <= px + 1;
	if (de & ~de_d) lines <= lines + 1;
	if (vs & ~vs_d) begin frames <= frames + 1; lastpx <= px; lastlines <= lines; px <= 0; lines <= 0; end
end
string dir = ".", got = "";
initial forever begin
	reg [7:0] c;
	@(negedge tx); #79500; for (int i = 0; i < 8; i++) begin c[i] = tx; #53000; end
	got = {got, string'(c & 8'h7f)};
end
task fr(input integer n); integer f; begin f = frames; wait (frames >= f + n); end endtask
task key(input [7:0] c, input bit down); begin @(negedge ck) dut.hps_io.key = {~dut.hps_io.key[10], down, 1'b0, c}; repeat (50) @(negedge ck); end endtask
task tap(input [7:0] c); begin key(c, 1); key(c, 0); end endtask
integer cur = 0;                                 // the cursor: 0 to 15 the top row, 16 to 24 the bottom one
task go(input integer s);
	if (s < 16) begin tap(8'h75); while (cur % 16 != s) begin tap(8'h74); cur = (cur % 16 + 1) % 16; end cur = s; end
	else begin
		tap(8'h72); if (cur < 16) cur = 16 + (cur > 8 ? 8 : cur);
		while (cur != s) begin tap(8'h74); cur = cur == 24 ? 16 : cur + 1; end
	end
endtask
task set(input integer s, input bit up); begin go(s); tap(up ? 8'h16 : 8'h45); fr(1); end endtask
// up (1): EXAMINE, DEPOSIT, RESET; down (2): EXAMINE NEXT, DEPOSIT NEXT
task spring(input integer s, input bit up); begin go(s); key(up ? 8'h16 : 8'h1e, 1); fr(1); key(up ? 8'h16 : 8'h1e, 0); fr(1); end endtask
task sw16(input [15:0] v); for (int i = 0; i < 16; i++) if (dut.switches_status[i] != {1'b0, v[15-i]}) set(i, v[15-i]); endtask
task load(input string n);
	integer f, c, i;
	begin
		f = $fopen({dir, "/", n, ".prog"}, "rb"); if (f == 0) begin $display("FAIL altair_emu: no program"); $finish; end
		@(negedge ck) dut.hps_io.dl = 1; repeat (10) @(negedge ck); i = 0;
		for (c = $fgetc(f); c != -1; c = $fgetc(f)) begin
			dut.hps_io.ad = i; dut.hps_io.da = c[7:0]; repeat (2) @(negedge ck); dut.hps_io.wr = 1; @(negedge ck) dut.hps_io.wr = 0;
			repeat (4) @(negedge ck); i++;
		end
		dut.hps_io.dl = 0; repeat (20) @(negedge ck); $fclose(f);
	end
endtask
task leds(input [15:0] a, input [7:0] d, input string what);
	begin
		if (dut.leds_status[20:35] !== a || dut.leds_status[10:17] !== d) begin bad++; $write("BAD "); end
		$display("%s: address LEDs %h, data LEDs %h, wanted %h %h", what, dut.leds_status[20:35], dut.leds_status[10:17], a, d);
	end
endtask

initial begin
	void'($value$plusargs("dir=%s", dir));
	#1000 rst = 0;
	fr(3);
	$display("picture: %0d lines, %0d pixels; switches OFF %b, STOP %b", lastlines, lastpx, dut.on_off, dut.pauseModeSW);
	if (lastlines != 720 || lastpx != 921600) begin bad++; $display("BAD picture"); end
	if (dut.on_off !== 1 || dut.pauseModeSW !== 1 || dut.cen !== 0 || dut.leds_status !== 0) begin bad++; $display("BAD start"); end
	load("count");                               // while OFF: lost, as on the DE10
	set(16, 0);
	if (dut.on_off !== 0 || dut.cen !== 1) begin bad++; $display("BAD ON"); end
	if (dut.machine.mainmem.ram.ram[7] !== 0) begin bad++; $display("BAD: loaded while OFF"); end
	load("count");
	for (int i = 0; i < 8; i++) if (dut.machine.mainmem.ram.ram[i] !== i) begin bad++; $display("BAD byte %0d: %h", i, dut.machine.mainmem.ram.ram[i]); end
	spring(21, 1); leds(16'h0000, 8'h00, "RESET");
	spring(19, 0); leds(16'h0001, 8'h01, "EXAMINE NEXT");
	spring(19, 0); leds(16'h0002, 8'h02, "EXAMINE NEXT");
	sw16(16'h0005);
	spring(19, 1); leds(16'h0005, 8'h05, "EXAMINE");
	set(14, 1); spring(20, 1); leds(16'h0005, 8'h07, "DEPOSIT");
	load("ask"); spring(21, 1); got = "";
	set(17, 0); fr(2);
	if (got != "READY?") begin bad++; $write("BAD "); end
	$display("RUN: the program said \"%s\"", got);
	set(17, 1); spring(21, 1); spring(21, 1);
	dut.hps_io.st[10] = 1;                       // Enable TurnMon
	sw16(16'hFD00); spring(19, 1); leds(16'hFD00, 8'h3E, "EXAMINE FD00"); got = "";
	set(17, 0); fr(2);
	if (got != "READY?") begin bad++; $write("BAD "); end
	$display("TurnMon said \"%s\"", got);
	dut.hps_io.st[0] = 1; repeat (100) @(negedge ck); dut.hps_io.st[0] = 0; fr(3);
	$display("menu Reset: OFF %b, STOP %b, byte 0 %h", dut.on_off, dut.pauseModeSW, dut.machine.mainmem.ram.ram[0]);
	if (dut.on_off !== 1 || dut.pauseModeSW !== 1 || dut.machine.mainmem.ram.ram[0] !== 8'h3E) begin bad++; $display("BAD menu Reset"); end
	$display("altair_emu: %s, %0d frames, %0d bad", bad ? "FAIL" : "PASS", frames, bad);
	$finish;
end
initial begin #20s; $display("altair_emu: FAIL, no end after 20 s"); $finish; end
endmodule
