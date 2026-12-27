// SPDX-License-Identifier: GPL-3.0-or-later
// The DE25 text of Aquarius.sv as a computer: its own ROM draws the start screen, RETURN starts BASIC, the picture is the
// video RAM's pixel by pixel, a key is echoed, a tape leaves the player as it should at both speeds, a cartridge lands at C000.
// hps_io is a stand-in the bench drives. Reads char.hex (aquarius_core.sh) from the current directory.
`timescale 1ns/1ps

module hps_io #(parameter CONF_STR = "") (
	input  wire        clk_sys,
	inout  wire [383:0] HPS_BUS,
	inout  wire [21:0] gamma_bus,
	output reg  [10:0] ps2_key = 0,
	output reg  [31:0] joystick_0 = 0, joystick_1 = 0,
	output reg   [1:0] buttons = 0,
	output reg         forced_scandoubler = 0,
	output reg  [31:0] status = 0,
	output reg         ioctl_wr = 0,
	output reg  [26:0] ioctl_addr = 0,
	output reg   [7:0] ioctl_dout = 0,
	output reg         ioctl_download = 0,
	output reg  [15:0] ioctl_index = 0
);
assign gamma_bus = 22'd0;
endmodule

module tb;
reg clk = 0, rst = 1;
always #8.73 clk = ~clk;
wire [7:0] vr, vg, vb;
wire       vde, ce_pixel;
emu dut(.CLK_50M(clk), .PLL_REFCLK(clk), .PLL_REFRST(1'b0), .RESET(rst), .HPS_BUS(), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080),
	.CE_PIXEL(ce_pixel), .VGA_R(vr), .VGA_G(vg), .VGA_B(vb), .VGA_DE(vde),
	.LFB_FMT(6'd0), .LFB_BASE(32'd0), .LFB_WIDTH(12'd0), .LFB_HEIGHT(12'd0), .LFB_STRIDE(14'd0),
	.CLK_AUDIO(1'b0), .SD_MISO(1'b0), .SD_CD(1'b1), .DDRAM_BUSY(1'b1), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0),
	.UART_CTS(1'b0), .UART_RXD(1'b1), .UART_DSR(1'b0), .USER_IN(7'h7F), .OSD_STATUS(1'b0));

integer fails = 0;
task check(input bit ok, input string what);
	if (ok) $display("ok   %s", what); else begin fails++; $display("FAIL %s", what); end
endtask

// status[6:5] CPU speed, [8:7] RAM (2: none, the shortest memory test), [9] fast tape
localparam [31:0] X8 = 32'h160, X1 = 32'h100, X1_FAST = 32'h300;

function automatic bit at(input int where, input string s);
	at = 1;
	for (int i = 0; i < s.len(); i++) if (dut.video_data.ram.mem[10'(where + i)] !== s[i]) at = 0;
endfunction
function automatic bit onscreen(input string s);
	onscreen = 0;
	for (int i = 0; i < 1000 - s.len(); i++) if (at(i, s)) onscreen = 1;
endfunction
function automatic int count(input byte c);
	count = 0;
	for (int i = 0; i < 1000; i++) if ((dut.video_data.ram.mem[i] | 8'h20) == c) count++;
endfunction
task until_screen(input string s, input int limit, output bit ok);      // looks every 20,000 clocks
	ok = 0;
	for (int i = 0; i < limit / 20000 && !ok; i++) begin repeat (20000) @(posedge clk); ok = onscreen(s); end
endtask
task key(input [7:0] code, input bit down);
	@(posedge clk) dut.hps_io.ps2_key <= {~dut.hps_io.ps2_key[10], down, 1'b0, code};
endtask
task tap(input [7:0] code);
	key(code, 1); repeat (3000000) @(posedge clk); key(code, 0); repeat (1500000) @(posedge clk);
endtask

byte file[$];
task load(input int index);
	@(posedge clk) begin dut.hps_io.ioctl_index <= 16'(index); dut.hps_io.ioctl_addr <= 0; dut.hps_io.ioctl_download <= 1; end
	repeat (4) @(posedge clk);
	foreach (file[i]) begin
		@(posedge clk) begin dut.hps_io.ioctl_dout <= file[i]; dut.hps_io.ioctl_wr <= 1; end
		@(posedge clk) dut.hps_io.ioctl_wr <= 0;
		@(posedge clk) dut.hps_io.ioctl_addr <= dut.hps_io.ioctl_addr + 1'd1;
	end
	repeat (4) @(posedge clk);
	@(posedge clk) dut.hps_io.ioctl_download <= 0;
endtask

// the tape signal: cycles of 2 ticks (a one) or 4 (a zero), two a bit; a byte is 0, eight bits from the top, 1, 1
int  cyc[$];
int  ticks = 0, clocks = 0, tick_len = 0;
bit  cass_q = 0, first = 1;
always @(posedge clk) begin
	cass_q <= dut.cass_in;
	clocks <= dut.ce_3k33 ? 1 : clocks + 1;
	if (dut.ce_3k33) tick_len <= clocks;
	if (dut.cass_in && !cass_q) begin
		if (!first) cyc.push_back(ticks);
		first = 0; ticks = dut.ce_3k33 ? 1 : 0;
	end else if (dut.ce_3k33) ticks++;
end
task play(input [31:0] st, input int want_tick, input int skip, input string what);
	bit ok; int n; bit [10:0] fr;
	dut.hps_io.status <= st;
	cyc.delete(); first = 1;
	load(2);
	repeat (8) @(posedge clk);
	check(dut.tape_req, {what, ": the player starts"});
	n = 0;
	while (dut.tape_req && n < 8000000) begin @(posedge clk); n++; end
	check(!dut.tape_req, {what, ": and ends"});
	check(tick_len == want_tick, $sformatf("%s: a tick is %0d clocks (%0d)", what, tick_len, want_tick));
	check(cyc.size() == 22 * file.size() - 1, $sformatf("%s: %0d cycles for %0d bytes", what, cyc.size(), file.size()));
	ok = cyc.size() == 22 * file.size() - 1;
	if (ok) foreach (file[i]) if (i >= skip) begin
		fr = {1'b0, file[i], 2'b11};
		for (int b = 0; b < 11; b++) for (int h = 0; h < 2; h++)
			if (22 * i + 2 * b + h < cyc.size() && cyc[22 * i + 2 * b + h] != (fr[10 - b] ? 2 : 4)) ok = 0;
	end
	check(ok, {what, ": every bit"});
endtask

// the sync periods, one field of the core's picture, and the changes of colour behind the mixer
int  t = 0, hs_t = 0, vs_t = 0, hs_p = 0, vs_p = 0;
bit  hq = 0, vq = 0;
int  px = 0, py = 0, edges = 0, shown = 0;
bit  hbq = 1;
bit [23:0] cap [0:63999];
bit [23:0] c0 = 0;
bit  [7:0] font [0:2047];
initial $readmemh("char.hex", font);
bit [23:0] pal [0:15] = '{{8'd0, 8'd0, 8'd0}, {8'd196, 8'd0, 8'd27}, {8'd7, 8'd191, 8'd0}, {8'd201, 8'd185, 8'd8},
	{8'd0, 8'd6, 8'd183}, {8'd184, 8'd0, 8'd210}, {8'd0, 8'd199, 8'd164}, {8'd255, 8'd255, 8'd255},
	{8'd191, 8'd191, 8'd191}, {8'd65, 8'd166, 8'd149}, {8'd131, 8'd40, 8'd144}, {8'd6, 8'd14, 8'd105},
	{8'd186, 8'd178, 8'd86}, {8'd60, 8'd152, 8'd47}, {8'd127, 8'd25, 8'd42}, {8'd0, 8'd0, 8'd0}};
always @(posedge clk) begin
	t <= t + 1; hq <= dut.HSync; vq <= dut.VSync;
	if (dut.HSync && !hq) begin hs_p <= t - hs_t; hs_t <= t; end
	if (dut.VSync && !vq) begin vs_p <= t - vs_t; vs_t <= t; end
	if (ce_pixel && vde) begin
		c0 <= {vr, vg, vb}; shown <= shown + 1;
		if ({vr, vg, vb} != c0) edges <= edges + 1;
	end
	if (dut.ce_pix) begin
		hbq <= dut.HBlank;
		if (dut.VBlank) begin px <= 0; py <= 0; end
		else if (dut.HBlank) begin px <= 0; if (!hbq) py <= py + 1; end
		else begin if (py < 200 && px < 320) cap[py * 320 + px] <= {dut.R, dut.G, dut.B}; px <= px + 1; end
	end
end
function automatic int wrong();       // pixels that differ from what the two video RAMs say
	bit [7:0] ch, co;
	wrong = 0;
	for (int y = 0; y < 200; y++) for (int x = 0; x < 320; x++) begin
		ch = dut.video_data.ram.mem[10'(y / 8 * 40 + x / 8)]; co = dut.video_color.ram.mem[10'(y / 8 * 40 + x / 8)];
		if (cap[y * 320 + x] !== pal[font[{ch, 3'(y)}][7 - x % 8] ? co[7:4] : co[3:0]]) wrong++;
	end
endfunction

initial begin
	bit ok; int a, e0, s0;
	@(posedge clk) dut.hps_io.status <= X8;             // while reset is high, after every initial value
	repeat (200) @(posedge clk); rst <= 0;
	until_screen("Press RETURN key to start", 30000000, ok);
	check(ok && at('h1A1, "BASIC") && at('h210, "Press RETURN key to start"), "the ROM draws the start screen in its place");
	repeat (3000000) @(posedge clk);
	check(hs_p == 3664 && vs_p == 959968, $sformatf("line %0d and field %0d clocks (3664, 959968)", hs_p, vs_p));
	key(8'h5A, 1);
	until_screen("Copyright", 60000000, ok); check(ok, "RETURN starts BASIC");
	key(8'h5A, 0);
	until_screen("Ok", 60000000, ok); check(ok, "BASIC says Ok");
	repeat (3000000) @(posedge clk);                    // the screen rests: three fields
	check(wrong() == 0, $sformatf("the picture: %0d of 64000 pixels differ from the video RAM", wrong()));
	e0 = edges; s0 = shown; repeat (959968) @(posedge clk);
	check(edges - e0 > 300 && shown - s0 > 60000, $sformatf("the mixer shows it: %0d pixels, %0d changes of colour", shown - s0, edges - e0));
	a = count("a"); tap(8'h1C); check(count("a") == a + 1, "the A key is echoed once");

	file = '{8'hA5, 8'h00, 8'h7E};
	play(X1, 17188, 0, "tape, normal speed");
	file.delete(); for (int i = 0; i < 40; i++) file.push_back(8'(i * 37 + 11));
	play(X1_FAST, 1074, 1, "second tape, fast, from its second byte");  // upstream sends the first one from the old address
	dut.hps_io.status <= X8;
	a = count("a"); tap(8'h1C); check(count("a") == a + 1, "the A key is still echoed after the tapes");

	file.delete(); for (int i = 0; i < 16384; i++) file.push_back(8'(i ^ (i >> 7)));
	fork load(1); begin repeat (40) @(posedge clk); check(dut.cpu_reset, "a cartridge download holds the CPU in reset"); end join
	ok = 1; foreach (file[i]) if (dut.main_ram.ram.mem[16'hC000 + 16'(i)] !== file[i]) ok = 0;
	check(ok, "the cartridge is at C000 to FFFF");
	repeat (4) @(posedge clk);
	check(dut.rom_loaded && !dut.cpu_reset, "and is switched in");
	if (fails == 0) $display("DONE"); else $display("FAIL %0d checks", fails);
	$finish;
end
endmodule
