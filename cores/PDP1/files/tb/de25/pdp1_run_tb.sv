// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core with a stub pll (108 MHz of its own) and hps_io (one tape, the menu's bits, keys). See pdp1_run.sh.
`timescale 1ps/1ps
module pll(input wire refclk, rst, output reg outclk_0 = 0, output wire locked);
initial begin                                                      // never on an edge of the 50 MHz clock
	#7;
	forever #4630 outclk_0 = ~outclk_0;
end
assign locked = 1;
endmodule

module hps_io #(parameter CONF_STR = "", PS2DIV = 0) (
	input  wire clk_sys, inout wire [45:0] HPS_BUS, inout wire [35:0] EXT_BUS, inout wire [21:0] gamma_bus,
	output wire [1:0] buttons, output reg [127:0] status, input wire [127:0] status_in, input wire status_set,
	input  wire [15:0] status_menumask, output wire forced_scandoubler, input wire video_rotated, new_vmode,
	input  wire [2:0] ps2_kbd_led_status, ps2_kbd_led_use,
	output reg  ioctl_download, ioctl_wr, output reg [26:0] ioctl_addr, output reg [7:0] ioctl_dout, output wire [15:0] ioctl_index,
	input  wire ioctl_upload_req, input wire [7:0] ioctl_upload_index, ioctl_din, input wire ioctl_wait,
	input  wire info_req, input wire [7:0] info, output reg [31:0] joystick_0, joystick_1, output reg [10:0] ps2_key
);
assign buttons = 0, forced_scandoubler = 0, ioctl_index = 1;
int late = 0;                                                      // bytes strobed while ioctl_wait was high
initial {status, ioctl_download, ioctl_wr, ioctl_addr, ioctl_dout, joystick_0, joystick_1, ps2_key} = '0;

task automatic key(input [7:0] code);
	for (int k = 1; k >= 0; k--) begin
		@(negedge clk_sys) ps2_key = {~ps2_key[10], k[0], 1'b0, code};
		repeat (20) @(negedge clk_sys);
	end
endtask

task automatic tape(input string name, input int gap);                       // the lane's rule: ioctl_wait is taken GAP - 3 after a byte
	int f, c, n = 0;
	bit w;
	f = $fopen(name, "rb");
	if (f == 0) $fatal(1, "no tape %s", name);
	@(negedge clk_sys) ioctl_download = 1;
	repeat (8) @(negedge clk_sys);
	c = $fgetc(f);
	while (c >= 0) begin
		ioctl_dout = c[7:0];
		ioctl_addr = 27'(n);
		ioctl_wr   = 1;
		late += int'(ioctl_wait);
		@(negedge clk_sys) ioctl_wr = 0;
		repeat (gap - 4) @(negedge clk_sys);
		do begin
			w = ioctl_wait;
			@(negedge clk_sys);
		end while (w);
		repeat (2) @(negedge clk_sys);
		n++;
		c = $fgetc(f);
	end
	$fclose(f);
	$display("tape: %0d bytes, %0d of them while ioctl_wait was high, at %0d us", n, late, $time / 1000000);
	repeat (2000) @(negedge clk_sys);
	ioctl_download = 0;
endtask
endmodule

module pdp1_run_tb;
reg clk = 0, reset = 1;
always #10000 clk = ~clk;
wire [7:0] r, g, b;
wire hs, vs, de, vclk;
emu emu(.CLK_50M(clk), .RESET(reset), .CLK_VIDEO(vclk), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de));

// what the picture is, whatever VGA_DE says
int unsigned h = 32'h811c9dc5, wide = 0, high = 0, wmax = 0, lit = 0, frames = 0, fails = 0;
reg hs1 = 1, vs1 = 1, de1 = 0;
event frame;
always @(posedge vclk) begin
	hs1 <= hs; vs1 <= vs; de1 <= de;
	h = (h ^ {6'd0, hs, vs, r, g, b}) * 32'h01000193;
	if (de) begin
		wide++;
		lit += (r | g | b) != 0;
	end
	if (de1 && !de) begin
		if (wide > wmax) wmax = wide;
		wide = 0;
		high++;
	end
	if (vs1 && !vs) -> frame;
end

// what the machine did: a run in which nothing happens proves nothing
reg strobe1 = 0, next1 = 0;
bit thrown = 0;
int dots = 0, typed = 0, words = 0, writes = 0, bright = 0;
always @(posedge clk) begin
	dots   += int'(emu.pixel_shift_wire);
	bright += int'(emu.pixel_shift_wire && emu.pixel_brightness_wire inside {[1:3]});
	typed  += int'(emu.char_strobe_w && !strobe1);
	words  += int'(emu.send_next_tape_char && !next1);
	writes += int'(emu.write_enable);
	strobe1 <= emu.char_strobe_w; next1 <= emu.send_next_tape_char;
end

int last = 1000000;
task automatic run(input int n);
	repeat (n) begin
		int unsigned m;
		@(frame);
		m = 32'h811c9dc5;
`ifdef PDP1_M10K
		for (int k = 0; k < 4096; k++) m = (m ^ 32'(emu.ram_memory.altsyncram_component.mem[k])) * 32'h01000193;
`else
		for (int k = 0; k < 4096; k++) m = (m ^ 32'(emu.ram_memory.ram.init.ram.mem[k])) * 32'h01000193;
`endif
		$display("frame %0d out %0d picture %h memory %h pc %o", frames, emu.current_output_device, h, m, emu.PC_out);
		if (frames == 3) $display("window %0d x %0d", wmax, high);
		if (lit < 50 && ((frames > 3 && frames < 17) || frames + 5 > last)) begin    // the tube may go dark during the load
			fails++;
			$display("FAIL frame %0d is black", frames);
		end
		{lit, high, wmax} = '0;
		frames++;
	end
endtask

string name;
int n, gap;
initial begin
	if (!$value$plusargs("tape=%s", name)) $fatal(1, "+tape=FILE");
	if (!$value$plusargs("frames=%d", n)) n = 40;
	if (!$value$plusargs("gap=%d", gap)) gap = 5;
	last = 17 + n;
	#1000000 reset = 0;
	run(8);                                                          // Spacewar from spacewar.mif
	emu.hps_io.joystick_0[4] = 1;                                    // a ship turns
	run(3);
	emu.hps_io.joystick_0[4] = 0;
	emu.hps_io.key(8'h0C);                                           // F4: the console, then the teletype, then the CRT again
	run(1);
	emu.hps_io.key(8'h06);                                           // F2, right, right, Enter: a test address switch
	repeat (2) emu.hps_io.key(8'h74);
	emu.hps_io.key(8'h5A);
	emu.hps_io.key(8'h06);                                           // a sense switch, in column 32
	emu.hps_io.key(8'h74);
	emu.hps_io.key(8'h5A);
	repeat (2) emu.hps_io.key(8'h06);                                // the top bit of the test word
	emu.hps_io.key(8'h5A);
	repeat (100) @(negedge clk);
	thrown = emu.test_address == 18'o020000 && emu.sense_switches == 6'o20 && emu.test_word == 18'o400000;
	emu.hps_io.key(8'h0B);                                           // F6 stop, F9 deposit, F8 examine
	emu.hps_io.key(8'h01);
	emu.hps_io.key(8'h0A);
	run(1);
	emu.hps_io.key(8'h83);                                           // F7 continue
	run(1);
	emu.hps_io.key(8'h0C);
	emu.hps_io.key(8'h1C);                                           // a letter on paper
	run(3);
	emu.hps_io.key(8'h0C);
	emu.hps_io.status[5] = 1;                                        // Enable RIM mode
	repeat (100) @(negedge clk);
	emu.hps_io.status[5] = 0;
	fork
		emu.hps_io.tape(name, gap);
		run(n);
	join
	if (emu.rim_mode_enabled || emu.ioctl_wait) begin
		fails++;
		$display("FAIL after the tape: rim mode %b, ioctl_wait %b", emu.rim_mode_enabled, emu.ioctl_wait);
	end
	$display("saw %0d dots (%0d bright), %0d letters, %0d words read in, %0d read by the program", dots, bright, typed, writes, words);
	if (!thrown) begin
		fails++;
		$display("FAIL the console's switches did not move as told");
	end
	if (dots < 1000 || writes < 10 || words < 10) begin
		fails++;
		$display("FAIL the machine did too little");
	end
	$display("END %0d failures", fails);
	$finish;
end
endmodule
