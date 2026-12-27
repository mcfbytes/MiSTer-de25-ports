// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/archie_fdc.sh: rtl/fdc with archimedes_top.v's parameters and a slow host. A 1024-byte sector is two requests;
// block number and drive must stand from each request to the end of its ack and be right, whatever the CPU changes meanwhile,
// and the data must arrive in both directions.
`timescale 1ns/1ps
module tb;
reg clk = 0; always #11.904762 clk = ~clk;
reg [2:0] c6 = 0; always @(posedge clk) c6 <= (c6 == 5) ? 3'd0 : c6 + 1'd1;   // 7 MHz

reg   [1:0] drive = 2'b11, mounted = 0;
reg         side = 1, rst_n = 0, sel = 0, rw = 1;
reg   [1:0] addr = 0;
reg   [7:0] din = 0;
wire  [7:0] dout;
wire        irq, drq;
wire [31:0] sd_lba;
wire  [1:0] sd_rd, sd_wr;
reg         sd_ack = 0, stb = 0;
reg   [7:0] ba = 0;
reg  [15:0] hd = 0;
wire [15:0] sd_din;
// the drive's real speed: a byte every 32 us, five sectors in 200 ms
fdc1772 #(.EXT_MOTOR(1'b1), .CLK_EN(16'd7000)) fdc(.clkcpu(clk), .clk8m_en(c6 == 0), .floppy_drive(drive), .floppy_side(side), .floppy_reset(rst_n),
	.floppy_step(), .floppy_motor(1'b1), .floppy_ready(), .irq(irq), .drq(drq), .cpu_addr(addr), .cpu_sel(sel), .cpu_rw(rw), .cpu_din(din), .cpu_dout(dout),
	.img_mounted(mounted), .img_wp(2'b00), .img_ds(1'b0), .img_size(32'd819200), .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack),
	.sd_buff_addr(ba), .sd_dout(hd), .sd_din(sd_din), .sd_dout_strobe(stb));

integer bad = 0, reqs = 0, what = 0, n, i;
integer want = 0;                                    // the first block of the sector
reg [1:0] wdrv = 0;
reg [7:0] disk [0:819199];                           // the images: drive 0 only holds data that is checked
function [7:0] pat(input integer a); pat = a * 7 + (a >> 8) * 13 + 5; endfunction
initial for (i = 0; i < 819200; i = i + 1) disk[i] = pat(i);

// ---- the host: takes the request late, reads the address then, and acks 256 words
reg [31:0] at; reg [1:0] rq; reg wr;
always begin
	@(posedge clk);
	if (|sd_rd || |sd_wr) begin
		#1 at = sd_lba; rq = sd_rd | sd_wr; wr = |sd_wr;
		if (at !== want + reqs % 2) begin bad = bad + 1; $display("BENCH request %0d asks for block %0d, not %0d", reqs, at, want + reqs % 2); end
		if (rq !== wdrv) begin bad = bad + 1; $display("BENCH request %0d on drives %b, not %b", reqs, rq, wdrv); end
		repeat (40) @(posedge clk);
		case (what)                                  // the inputs move before the host has read the address
			1: begin @(posedge clk) #1 side = ~side; end
			2: begin @(posedge clk) #1 drive = ~drive; end
			3: begin @(posedge clk) #1 fdc.sector = 8'd1; end   // a new command's sector, after a Force Interrupt
			4: begin @(posedge clk) #1 fdc.track = 8'd3; end
			default: ;
		endcase
		repeat (400) @(posedge clk);
		if (sd_lba !== at || (sd_rd | sd_wr) !== rq) begin bad = bad + 1; $display("BENCH request %0d moved: block %0d to %0d, drives %b to %b", reqs, at, sd_lba, rq, sd_rd | sd_wr); end
		sd_ack = 1;
		for (i = 0; i < 256; i = i + 1) begin
			#1 ba = i; repeat (3) @(posedge clk);
			#1 if (wr) {disk[at * 512 + 2 * i + 1], disk[at * 512 + 2 * i]} = sd_din;
			else begin hd = {disk[at * 512 + 2 * i + 1], disk[at * 512 + 2 * i]}; stb = 1; @(posedge clk) #1 stb = 0; end
			@(posedge clk);
		end
		if (sd_lba !== at) begin bad = bad + 1; $display("BENCH request %0d moved during its ack", reqs); end
		#1 sd_ack = 0; reqs = reqs + 1;
		repeat (2) @(posedge clk);
	end
end

task cpu_wr(input [1:0] a, input [7:0] v); begin
	@(posedge clk) #1 begin addr = a; din = v; rw = 0; sel = 1; end
	repeat (6) @(posedge clk); #1 sel = 0; rw = 1; repeat (12) @(posedge clk);
end endtask
task cpu_rd(input [1:0] a, output [7:0] v); begin
	@(posedge clk) #1 begin addr = a; rw = 1; sel = 1; end
	repeat (6) @(posedge clk); #1 v = dout; sel = 0; repeat (6) @(posedge clk);
end endtask
reg [7:0] v;
// the first command waits for six index pulses, about 1.5 s; one sector of DRIVE, SIDE and TRACK; W: what the CPU changes while the request is up
integer i2, t;
task go(input write, input [1:0] d, input s, input [7:0] trk, input [7:0] sec, input integer w); begin
	#1 drive = d; side = s; wdrv = ~d; what = 0;
	want = 2 * (10 * trk + (s ? 0 : 5) + sec); reqs = 0;
	repeat (64) @(posedge clk);
	cpu_wr(1, trk); cpu_wr(2, sec); what = w;
	cpu_wr(0, write ? 8'hA0 : 8'h80);
	n = 0;
	for (i2 = 0; i2 < 1024 && n < 120000000; i2 = i2 + 1) begin
		while (!drq && n < 120000000) begin @(posedge clk) n = n + 1; end
		if (write) cpu_wr(3, pat(i2 * 3 + trk)); else begin
			cpu_rd(3, v);
			if (v !== disk[want * 512 + i2]) begin bad = bad + 1; if (bad < 8) $display("BENCH byte %0d of track %0d: %h, wanted %h", i2, trk, v, disk[want * 512 + i2]); end
		end
	end
	while (reqs < 2 && n < 120000000) begin @(posedge clk) n = n + 1; end
	#1 drive = d; side = s;
	while (!irq && n < 120000000) begin @(posedge clk) n = n + 1; end
	if (n >= 120000000) begin bad = bad + 1; $display("BENCH track %0d sector %0d: no end", trk, sec); end
	if (reqs != 2) begin bad = bad + 1; $display("BENCH %0d requests for a sector", reqs); end
	if (write) for (i2 = 0; i2 < 1024; i2 = i2 + 1) if (disk[want * 512 + i2] !== pat(i2 * 3 + trk)) begin
		bad = bad + 1; $display("BENCH byte %0d written as %h", i2, disk[want * 512 + i2]); i2 = 1024;
	end
	cpu_rd(0, v); repeat (200) @(posedge clk);
end endtask
initial begin
	repeat (20) @(posedge clk);
	#1 mounted = 2'b11; repeat (8) @(posedge clk); #1 mounted = 0; rst_n = 1;
	repeat (1000) @(posedge clk);
	// writes: the inputs move during each request, as after a Force Interrupt or a change of the drive latch
	for (t = 0; t < 5; t = t + 1) go(1, 2'b10, t[0], 8'd0, t, t);
	for (t = 0; t < 5; t = t + 1) go(0, 2'b10, t[0], 8'd0, t, 0);
	go(0, 2'b01, 1, 8'd0, 8'd2, 0);
	if (bad == 0) $display("PASS fdc"); else $display("FAIL fdc: %0d faults", bad);
	$finish;
end
initial begin #(64'd12000000000) $display("FAIL fdc: did not finish"); $finish; end
endmodule
