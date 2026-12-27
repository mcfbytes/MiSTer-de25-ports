// SPDX-License-Identifier: GPL-3.0-or-later
// The front panel of this branch beside upstream's: every pixel, sync, blank and switch equal on every clock over 80
// frames (+short: six), with the cursor moved and switches thrown; the first frame must find 36 LEDs and 25 switches. Before that the
// packed background against the original over the whole 20-bit address range, and altair_ram_a5 against upstream's RAM.
// The LED word changes only while the picture is on, as this branch takes it one clock later than upstream does.
`timescale 1ns/1ps
module altair_panel_tb;

reg clk = 0;
always #25 clk = ~clk;                       // 20 MHz
integer bad = 0;

// ---- the ROM
reg  [19:0] a = 0;
wire  [3:0] qu, qd;
up_sram_image #(.ADDR_WIDTH(20), .DATA_WIDTH(4), .DEPTH(640000), .MEMFILE("./graphics/background.mif")) ru (.address(a), .clock(clk), .q(qu));
sram_image    #(.ADDR_WIDTH(20), .DATA_WIDTH(4), .DEPTH(640000), .MEMFILE("./graphics/background.mif")) rd (.address(a), .clock(clk), .q(qd));

// ---- the RAM, with random enables
reg        we = 0, re = 0, cen = 0;
reg  [7:0] wa = 0, wd = 0;
wire [7:0] mu, md;
wire       gclk = clk & cen;                 // cen changes while clk is low
up_ram_memory #(.DATA_WIDTH(8), .ADDR_WIDTH(8)) mu_i (.clk(gclk), .addr(wa), .data_in(wd), .rd(re), .we(we), .data_out(mu));
ram_memory    #(.DATA_WIDTH(8), .ADDR_WIDTH(8)) md_i (.clk(clk), .cen(cen), .addr(wa), .data_in(wd), .rd(re), .we(we), .data_out(md));

// ---- the panel
reg         reset = 1, cmp = 0;                 // 80 frames
reg  [35:0] leds = 36'h5A5A5A5A5;
reg  [10:0] key = 0;
wire [26:0] pu, pd;
wire  [1:0] su [0:24], sd [0:24];
up_front_panel up (.reset(reset), .clk(clk), .leds_status_in(leds), .switches_status(su), .ps2_key(key), .vga_r(pu[7:0]), .vga_g(pu[15:8]),
	.vga_b(pu[23:16]), .vga_hs(pu[24]), .vga_vs(pu[25]), .vga_blank(), .vga_h_blank(), .vga_v_blank(pu[26]));
front_panel    de (.reset(reset), .clk(clk), .leds_status_in(leds), .switches_status(sd), .ps2_key(key), .vga_r(pd[7:0]), .vga_g(pd[15:8]),
	.vga_b(pd[23:16]), .vga_hs(pd[24]), .vga_vs(pd[25]), .vga_blank(), .vga_h_blank(), .vga_v_blank(pd[26]));
integer pix = 0, frames = 0, lit = 0, f0;
reg  [35:0] seen0 = 0, seen1 = 0;
always @(leds) begin seen0 = seen0 | ~leds; seen1 = seen1 | leds; end
always @(negedge clk) if (cmp) begin
	pix++;
	if (pd[23:0] != 0) lit++;
	if (pu !== pd) begin bad++; if (bad < 20) $display("DIFF %t x %0d y %0d: %h upstream %h", $time, de.current_x, de.current_y, pd, pu); end
	for (int i = 0; i < 25; i++) if (su[i] !== sd[i]) begin bad++; if (bad < 20) $display("DIFF %t switch %0d: %h %h", $time, i, sd[i], su[i]); end
end
always @(negedge pd[26]) if (!reset) begin frames++; #1000 leds <= {$urandom, $urandom}; end

task hit(input [7:0] c); begin @(negedge clk) key = {~key[10], 1'b1, 1'b0, c}; repeat (4000) @(negedge clk); key = {~key[10], 1'b0, 1'b0, c}; end endtask
initial begin
	for (int i = 0; i < 1048576 + 2; i++) begin
		@(negedge clk);
		if (i >= 2) begin                    // the address of two clocks ago
			if (i - 2 < 640000 ? qu !== qd : qd !== 4'd15) begin bad++; if (bad < 20) $display("DIFF rom %h: %h upstream %h", i - 2, qd, qu); end
		end
		a = i[19:0];
	end
	for (int i = 0; i < 200000; i++) begin
		@(negedge clk);
		if (mu !== md) begin bad++; if (bad < 20) $display("DIFF ram: %h upstream %h", md, mu); end
		{we, re} = $urandom; cen = $urandom_range(3) != 0; wa = $urandom_range(15); wd = $urandom;
	end
	we = 0; re = 0; cen = 0;
	repeat (20) @(negedge clk); reset = 0;
	repeat (10) @(negedge clk); cmp = 1;
	wait (frames == 2);
	if (de.led_count != 36 || de.switch_count != 25) begin bad++; $display("found %0d LEDs, %0d switches", de.led_count, de.switch_count); end
	if (sd[16] !== 2'd1 || sd[17] !== 2'd1) begin bad++; $display("ON/OFF, RUN/STOP start at %h %h", sd[16], sd[17]); end
	hit(8'h72); hit(8'h45);                  // down to OFF/ON, 0: ON
	wait (frames == 3);
	if (sd[16] !== 2'd0) begin bad++; $display("OFF/ON did not move"); end
	hit(8'h74); hit(8'h16);
	wait (frames == 4);
	if (!$test$plusargs("short")) begin
	hit(8'h74); hit(8'h74);                  // EXAMINE: 1 and 2 held for more than a frame, then let go
	for (int k = 0; k < 2; k++) begin
		@(negedge clk) key = {~key[10], 2'b10, k == 0 ? 8'h16 : 8'h1e};
		repeat (1300000) @(negedge clk);
		if (sd[19] !== (k == 0 ? 2'd2 : 2'd1)) begin bad++; $display("spring switch held: %h", sd[19]); end
		key = {~key[10], 2'b00, key[7:0]};
		repeat (1300000) @(negedge clk);
		if (sd[19] !== 2'd0) begin bad++; $display("spring switch let go: %h", sd[19]); end
	end
	hit(8'h75);                              // the top row: every one of the 16 sense and address switches up, then down
	for (int k = 0; k < 32; k++) begin
		hit(k < 16 ? 8'h16 : 8'h45); f0 = frames; wait (frames == f0 + 2);
		if (sd[(k + 3) % 16] !== (k < 16 ? 2'd1 : 2'd0)) begin bad++; $display("switch %0d: %h", (k + 3) % 16, sd[(k + 3) % 16]); end
		hit(8'h74);
	end
	for (int i = 0; i < 36; i++) if (seen0[i] !== 1'b1 || seen1[i] !== 1'b1) begin bad++; $display("LED %0d never changed", i); end
	end
	if (lit < 100000) begin bad++; $display("only %0d lit pixels", lit); end
	$display("altair_panel: %s, %0d pixels, %0d bad", bad ? "FAIL" : "PASS", pix, bad);
	$finish;
end
endmodule

`ifdef NETLIST
// the panels as yosys builds them (altair_panel.sh), with the array port of the text put back
`define PANEL(NAME, NET) \
module NAME (input reset, input clk, input [0:35] leds_status_in, output [1:0] switches_status [0:24], input [10:0] ps2_key, \
	output [7:0] vga_r, output [7:0] vga_g, output [7:0] vga_b, output vga_hs, output vga_vs, output vga_blank, output vga_h_blank, output vga_v_blank); \
wire [0:49] sw; \
wire [31:0] led_count = nl.led_count, switch_count = nl.switch_count; \
wire [10:0] current_x = nl.current_x; \
wire  [9:0] current_y = nl.current_y; \
generate for (genvar i = 0; i < 25; i++) begin : g assign switches_status[i] = sw[2*i +: 2]; end endgenerate \
NET nl (.reset(reset), .clk(clk), .leds_status_in(leds_status_in), .switches_status(sw), .ps2_key(ps2_key), .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b), \
	.vga_hs(vga_hs), .vga_vs(vga_vs), .vga_blank(vga_blank), .vga_h_blank(vga_h_blank), .vga_v_blank(vga_v_blank)); \
endmodule
`PANEL(up_front_panel, up_front_panel_nl)
`PANEL(front_panel, front_panel_nl)
`endif
