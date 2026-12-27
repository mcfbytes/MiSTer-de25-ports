// SPDX-License-Identifier: GPL-3.0-or-later
// The machine of this branch (one clock and an enable) beside upstream's (a clock gated by OFF, a UART clocked by a
// register), both on the same switches, program file and serial line: every bus and status output equal on every clock
// that runs. Two differences are allowed, one clock each: tx, and the data LEDs when the UART's byte arrives.
// Then what the programs do: eight known bytes, DEPOSIT read back, an echo, a question on the terminal.
//   +arm=panel  EXAMINE, DEPOSIT, RESET, single steps        +arm=run     OFF and ON, RUN and STOP at random places
//   +arm=rand   a random program with OFF and ON all along   +arm=serial  the echo, the question, the TurnMon ROM
//   +dir=DIR    altair_prog.py's programs   +real=1  the machine's own software (rtl/roms/games and turnmon_mem.v)
`timescale 1ns/1ps
module altair_machine_tb;

reg clk = 0;
always #10 clk = ~clk;                       // 50 MHz
reg  off = 0;                                // changes only while clk is low, so upstream's gated clock is clean
wire gclk = clk & ~off;

reg        stop = 0, step = 0, rx = 1;
reg  [7:0] sa = 0, sense = 0;
reg  [4:0] pb = 0;                           // RESET, DEPOSIT NEXT, DEPOSIT, EXAMINE NEXT, EXAMINE
reg        dl = 0, wr = 0, tm = 0;
reg        hold = 0, ready = 1;              // the board ties them off; the random program uses them too
reg [24:0] ad = 0;
reg  [7:0] da = 0;

`define COMMON .reset(1'b0), .rx(rx), .hold_in(hold), .ready_in(ready), .pauseModeSW(stop), .stepPB(step), \
	.dataOraddrIn(sa), .addrOrSenseIn(sense), .examinePB(pb[0]), .examine_nextPB(pb[1]), .depositPB(pb[2]), \
	.deposit_nextPB(pb[3]), .resetPB(pb[4]), .prg_sel(3'd0), .enable_turn_mon(tm), .ioctl_download(dl), \
	.ioctl_wr(wr), .ioctl_addr(ad), .ioctl_dout(da), .img_mounted(1'b0)

wire        u_tx, d_tx;
wire [28:0] u_s, d_s;
wire  [7:0] u_d, d_d, u_g, d_g;
up_altair up (.clk(gclk), `COMMON, .tx(u_tx), .sync(u_s[0]), .interrupt_ack(u_s[1]), .n_memWR(u_s[2]), .io_stack(u_s[3]),
	.halt_ack(u_s[4]), .ioWR(u_s[5]), .m1(u_s[6]), .ioRD(u_s[7]), .memRD(u_s[8]), .inte_o(u_s[9]), .hlda_o(u_s[10]),
	.wait_o(u_s[11]), .addrLEDs(u_s[27:12]), .debugLED(u_g), .dataLEDs(u_d), .ioctl_wait());
altair    de (.clk(clk), .cen(~off), `COMMON, .tx(d_tx), .sync(d_s[0]), .interrupt_ack(d_s[1]), .n_memWR(d_s[2]), .io_stack(d_s[3]),
	.halt_ack(d_s[4]), .ioWR(d_s[5]), .m1(d_s[6]), .ioRD(d_s[7]), .memRD(d_s[8]), .inte_o(d_s[9]), .hlda_o(d_s[10]),
	.wait_o(d_s[11]), .addrLEDs(d_s[27:12]), .debugLED(d_g), .dataLEDs(d_d), .ioctl_wait());
assign u_s[28] = up.wr_n;
assign d_s[28] = de.wr_n;

integer   intas = 0, bad = 0, runs = 0, late = 0, stops = 0, cycles = 0, writes = 0;
reg       sync_d = 0;
reg       u_tx1 = 1;
reg [7:0] u_d1 = 0;
always @(posedge clk) begin
	#5;
	if (off) begin                           // a stopped machine shows what it showed
		if (u_s !== d_s) begin bad++; if (bad < 20) $display("DIFF %t OFF: bus %h upstream %h", $time, d_s, u_s); end
	end else begin
		runs++;
		sync_d <= u_s[0];
		if (u_s[0] & ~sync_d) cycles++;       // SYNC: one a bus cycle
		if (~up.wr_n) writes++;
		if (u_s[1]) intas++;
		if (u_s !== d_s || u_g !== d_g) begin bad++; if (bad < 20) $display("DIFF %t bus %h %h upstream %h %h", $time, d_s, d_g, u_s, u_g); end
		if (runs > 200 && d_tx !== u_tx1) begin bad++; if (bad < 20) $display("DIFF %t tx %b upstream %b", $time, d_tx, u_tx1); end
		if (d_d === u_d) late = 0;
		else begin
			late++;
			if (late > 1 || d_d !== u_d1) begin bad++; if (bad < 20) $display("DIFF %t data %h upstream %h", $time, d_d, u_d); end
		end
		u_tx1 = u_tx; u_d1 = u_d;
	end
end

// OFF for a few clocks now and then, at any place of the machine's schedule; the switches may move meanwhile
integer gap = 0, len = 1;
initial forever begin
	@(negedge clk); #1;
	if (gap != 0 && $urandom_range(gap) == 0) begin
		off = 1; stops++;
		repeat (1 + $urandom_range(len)) @(negedge clk);
		#1 off = 0;
	end
end

task ticks(input integer n); repeat (n) @(negedge clk); #1; endtask
task press(input integer b); pb[b] = 1; ticks(330000); pb[b] = 0; ticks(330000); endtask
task load(input string name, input string own);
	integer f, c, i, g;
	string file;
	begin
		file = real_sw ? {"rtl/roms/games/", name, ".rom"} : {dir, "/", own, ".prog"};
		g = gap; gap = 0; ticks(200);        // the program file is lost while the machine is OFF, as on the DE10
		f = $fopen(file, "rb");
		if (f == 0) begin $display("FAIL altair_machine: no %s", file); $finish; end
		dl = 1; ticks(10); i = 0;
		for (c = $fgetc(f); c != -1; c = $fgetc(f)) begin
			ad = i; da = c[7:0]; ticks(3); wr = 1; ticks(2 + (i % 2)); wr = 0; ticks(9); i++;   // clk_sys 20 MHz: 2 or 3 clocks
		end
		dl = 0; ticks(20); $fclose(f); gap = g;
		for (int k = 0; k < 8192; k++) if (up.mainmem.ram[k] !== de.mainmem.ram.ram[k]) begin bad++; $display("DIFF ram %h", k); break; end
	end
endtask
task expect8(input [7:0] v, input string what);
	if (d_d !== v) begin bad++; $display("%t %s: address %h, data LEDs %h, wanted %h", $time, what, d_s[27:12], d_d, v); end
	else $display("panel: %s: address %h, data %h", what, d_s[27:12], d_d);
endtask

string got = "";
initial forever begin                        // the terminal: the core's bit is 106 clocks of 2 MHz
	reg [7:0] b;
	@(negedge d_tx); #79500;
	for (int i = 0; i < 8; i++) begin b[i] = d_tx; #53000; end
	got = {got, string'(b & 8'h7f)};
end
task send(input [7:0] c);                    // 52.16 us a bit, the serial lane's; each change is kept away from a UART clock
	reg [9:0] w;
	w = {1'b1, c, 1'b0};
	for (int i = 0; i < 10; i++) begin
		do @(negedge clk); while (de.freq_cpu.cnt_pos != 15);
		#1 rx = w[i]; #52160;
	end
	#1000000;                                // the core drops an echo written while it still sends
endtask
function automatic bit has(input string s, input string t);
	for (int i = 0; i + t.len() <= s.len(); i++) if (s.substr(i, i + t.len() - 1) == t) return 1;
	return 0;
endfunction

string  arm = "panel", dir = ".", want;
integer real_sw = 0;
initial begin
	void'($value$plusargs("arm=%s", arm)); void'($value$plusargs("dir=%s", dir)); void'($value$plusargs("real=%d", real_sw));
	gap = 12; len = 3; ticks(5000); gap = 0; ticks(1000);   // power-up: ON and running, as before the panel is found; the boot jump runs
	stop = 1; off = 1; ticks(5000); off = 0; ticks(100);
	case (arm)
	"panel": begin
		gap = 30; len = 3;
		load("zeroToSeven", "count");
		press(4);
		expect8(8'h00, "RESET");
		for (int i = 1; i < 8; i++) begin press(1); expect8(i, "EXAMINE NEXT"); end
		// upstream's panel, kept: DEPOSIT NEXT writes where the machine stands and does not step, and an EXAMINE first runs
		// the high address byte of the EXAMINE before it as an opcode (de25/NOTES.md, "Upstream bugs"), so page 0 comes first
		sense = 8'h00; sa = 8'h23; press(0);
		sa = 8'hA5; press(2); expect8(8'hA5, "DEPOSIT");
		press(1); sa = 8'h5A; press(2); expect8(8'h5A, "EXAMINE NEXT, DEPOSIT");
		sa = 8'h23; press(0); expect8(8'hA5, "EXAMINE");
		press(1); expect8(8'h5A, "EXAMINE NEXT");
		sa = 8'hC3; press(3); expect8(8'hC3, "DEPOSIT NEXT");
		if (d_s[27:12] !== 16'h0024) begin bad++; $display("DEPOSIT NEXT: address %h", d_s[27:12]); end
		sense = 8'hFB; sa = 8'h10; press(0); sa = 8'h77; press(2); expect8(8'h77, "stack RAM");
		press(1); sa = 8'h78; press(2); expect8(8'h78, "stack RAM + 1");
		sa = 8'h10; press(0); expect8(8'h77, "stack RAM again");   // FB is EI: harmless
		load("StatusLights", "lights");
		press(4);
		repeat (120) begin step = 1; ticks(400 + $urandom_range(60)); step = 0; ticks(400 + $urandom_range(60)); end
		if (d_s[4] !== 1'b1) begin bad++; $display("the steps did not reach HLT"); end
	end
	"run": begin
		load("killbits", "sweep");
		press(4); stop = 0;
		repeat (1500) begin
			ticks($urandom_range(3000)); off = 1; ticks($urandom_range(40)); off = 0; stops++;
			ticks($urandom_range(3000)); if ($urandom_range(3) == 0) begin stop = 1; ticks($urandom_range(200)); stop = 0; end
			sense = $urandom;
		end
	end
	"rand": begin
		load("killbits", "rand");
		press(4); stop = 0; gap = 12; len = 4;
		repeat (500) begin
			ticks(5000 + $urandom_range(5000)); sense = $urandom;
			hold = $urandom; ready = $urandom; ticks($urandom_range(600)); hold = 0; ticks($urandom_range(100)); ready = 1;
		end
		repeat (100) begin                       // the interrupt input, which nothing drives; last, as it derails the program
			up.intr = 1; de.intr = 1; ticks($urandom_range(3000)); up.intr = 0; de.intr = 0; ticks($urandom_range(6000));
		end
	end
	"serial": begin
		load("serialporttest", "echo");
		press(4); stop = 0; ticks(20000); got = "";
		gap = 1500; len = 1;                     // rare: the terminal's bits do not stop with the machine
		send("H"); send("i"); send("!"); #2000000;
		if (got != "Hi!") begin bad++; $display("echo: \"%s\"", got); end
		stop = 1; ticks(1000);
		load("basic4k32", "ask");
		want = real_sw ? "MEMORY SIZE?" : "READY?";
		sense = 8'hFD; press(4); got = ""; stop = 0;
		for (int i = 0; i < 400 && !has(got, want); i++) #5000000;
		$display("the program said: %s", got);
		if (!has(got, want)) begin bad++; $display("no question after 2 s"); end
		stop = 1; ticks(1000);
		// RESET twice first: upstream's RESET and EXAMINE feed their JMP into whatever instruction the CPU stopped in
		press(4); press(4); tm = 1; sense = 8'hFD; sa = 8'h00; press(0);
		if (d_s[27:12] !== 16'hFD00) begin bad++; $display("EXAMINE FD00: address %h", d_s[27:12]); end
		 got = ""; stop = 0;
		want = real_sw ? "." : "READY?";
		for (int i = 0; i < 100 && !has(got, want); i++) #5000000;
		$display("TurnMon said: %s", got);
		if (!has(got, want)) begin bad++; $display("TurnMon: silent"); end
	end
	default: begin bad++; $display("no arm %s", arm); end
	endcase
	if (arm == "rand" && intas < 100) begin bad++; $display("no interrupt was taken"); end
	if (runs < 1000000 || stops < 20 || cycles < 50 || writes < 20) begin bad++; $display("too little happened"); end
	$display("altair_machine %s: %s, %0d clocks compared, %0d OFF, %0d cycles, %0d write clocks, %0d bad", arm, bad ? "FAIL" : "PASS",
		runs, stops, cycles, writes, bad);
	$finish;
end
endmodule
