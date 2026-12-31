// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/archie_mount.sh: a disk put in by the host's two messages, through the real hps_io with Archie.sv's parameters,
// into the floppy controller, and a sector read back over the block commands 0x16 and 0x17. +SEND: 1 the size, 2 the mount.
// +WP: the write protection of the two drives instead, as the status after a restore and after a write shows it.
`timescale 1ns/1ps
module tb;
reg clk = 0; always #11.904762 clk = ~clk;
reg [2:0] c6 = 0; always @(posedge clk) c6 <= (c6 == 5) ? 3'd0 : c6 + 1'd1;   // 7 MHz
reg         en = 0, stb = 0;
reg  [15:0] w = 0;
`ifdef MISTER_DE25
wire [383:0] bus;
`else
wire  [45:0] bus;
`endif
assign bus[45:38] = 0, bus[35:33] = {1'b0, en, stb}, bus[31:16] = w;
wire [35:0] ext; assign ext[32] = 0;
wire  [1:0] mounted, sd_rd, sd_wr, sd_ack;
wire [63:0] size;
wire        ro, bwr, irq, drq;
wire        img_wp = ro;                         // archimedes_top.v's name; `IMG_WP is what it gives the controller
wire [31:0] lba;
wire [12:0] ba;
wire [15:0] bdout, bdin;
hps_io #(.CONF_STR("Archie;;"), .WIDE(1), .VDNUM(2)) io(.clk_sys(clk), .HPS_BUS(bus), .EXT_BUS(ext), .sd_lba('{lba, lba}), .sd_blk_cnt('{6'd0, 6'd0}),
	.sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(ba), .sd_buff_dout(bdout), .sd_buff_din('{bdin, bdin}), .sd_buff_wr(bwr),
	.img_mounted(mounted), .img_size(size), .img_readonly(ro));
reg   [1:0] drive = 2'b11, addr = 0;
reg         sel = 0, rw = 1, rst_n = 0;
reg   [7:0] din = 0;
wire  [7:0] dout;
fdc1772 #(.EXT_MOTOR(1'b1), .CLK_EN(16'd7000)) fdc(.clkcpu(clk), .clk8m_en(c6 == 0), .floppy_drive(drive), .floppy_side(1'b1), .floppy_reset(rst_n),
	.floppy_step(), .floppy_motor(1'b1), .floppy_ready(), .irq(irq), .drq(drq), .cpu_addr(addr), .cpu_sel(sel), .cpu_rw(rw), .cpu_din(din), .cpu_dout(dout),
	.img_mounted(mounted), .img_wp(`IMG_WP), .img_ds(1'b0), .img_size(size[31:0]), .sd_lba(lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(|sd_ack),
	.sd_buff_addr(ba[7:0]), .sd_dout(bdout), .sd_din(bdin), .sd_dout_strobe(bwr));

task word(input [15:0] v); begin @(negedge clk); w = v; stb = 1; @(negedge clk); stb = 0; repeat (6) @(negedge clk); end endtask
task open(input [15:0] c); begin @(negedge clk); en = 1; word(c); end endtask
task shut; begin @(negedge clk); en = 0; repeat (8) @(negedge clk); end endtask
integer blocks = 0, send = 3, d, i, n, bad = 0;
reg busy = 0;
function [15:0] pat(input integer b, input integer k); pat = b * 517 + k * 31 + 9; endfunction
task serve; integer k, b, q; begin              // the host's poll and its answer
	q = sd_rd[1]; b = lba; open(16'h0017 | (q << 8)); for (k = 0; k < 256; k = k + 1) word(pat(b + 4096 * q, k)); shut; blocks = blocks + 1;
end endtask
task cpu_wr(input [1:0] a, input [7:0] v); begin @(posedge clk) #1 begin addr = a; din = v; rw = 0; sel = 1; end repeat (6) @(posedge clk); #1 sel = 0; rw = 1; repeat (12) @(posedge clk); end endtask
task cpu_rd(input [1:0] a, output [7:0] v); begin @(posedge clk) #1 begin addr = a; rw = 1; sel = 1; end repeat (6) @(posedge clk); #1 v = dout; sel = 0; repeat (6) @(posedge clk); end endtask
reg [7:0] v; reg [15:0] e;
task put(input integer dr, input rdonly, input there); begin
	open(16'h001D); word(there ? 16'h8000 : 16'd0); word(there ? 16'h000C : 16'd0); word(0); word(0); shut;
	open(16'h001C); word((16'd1 << dr) | (rdonly << 7)); shut;
end endtask
task show(input [1:0] want, input wr); integer dr; begin          // status bit 6 of both drives, want[i] for drive i
	for (dr = 0; dr < 2; dr = dr + 1) begin
		drive = ~(2'b01 << dr); repeat (64) @(posedge clk); cpu_wr(1, 8'd0); cpu_wr(2, 8'd1); cpu_wr(0, wr ? 8'hA0 : 8'h00); n = 0;
		while (!irq && n < 300000000) begin @(posedge clk) n = n + 1; if (drq) cpu_wr(3, 8'h5A); end
		cpu_rd(0, v); if (v[6] !== want[dr] || n >= 300000000) begin bad = bad + 1; $display("BENCH drive %0d after a %0s: status %h, protected should be %0d", dr, wr ? "write" : "restore", v, want[dr]); end
	end
end endtask
initial begin
	if ($test$plusargs("WP")) begin
		repeat (20) @(posedge clk); rst_n = 1; repeat (200) @(posedge clk);
		fork forever begin @(posedge clk); if (|sd_rd) serve; else if (|sd_wr) begin open(16'h0018 | (sd_wr[1] << 8)); for (i = 0; i < 256; i = i + 1) word(0); shut; end end join_none
		put(0, 1, 1); put(1, 0, 1); show(2'b01, 0); show(2'b01, 1);  // drive 0 protected, 1 not
		put(1, 1, 1); show(2'b11, 0);                               // 1 changes, 0 stays
		put(0, 0, 1); show(2'b10, 0); show(2'b10, 1);               // 0 changes, 1 stays
		put(1, 1, 0); show(2'b00, 0);                               // 1 ejected, the host's bit up: none
		put(1, 1, 1); put(0, 1, 1); show(2'b11, 0); put(1, 0, 1); show(2'b01, 0); put(0, 1, 0); show(2'b00, 0);
		if (bad == 0) $display("PASS"); else $display("FAIL"); $finish;
	end
	if ($value$plusargs("SEND=%d", send)) ;
	repeat (20) @(posedge clk); rst_n = 1; repeat (200) @(posedge clk);
	for (d = 0; d < 2; d = d + 1) begin
		if (send & 1) begin open(16'h001D); word(16'h8000); word(16'h000C); word(0); word(0); shut; end   // 819,200
		if (send & 2) begin open(16'h001C); word(16'd1 << d); shut; end
	end
	fork forever begin @(posedge clk); if (|sd_rd) serve; end join_none
	for (d = 0; d < 2; d = d + 1) begin
		drive = ~(2'b01 << d); blocks = 0; repeat (64) @(posedge clk);
		cpu_wr(1, 8'd2); cpu_wr(2, 8'd3); cpu_wr(0, 8'h80);         // track 2, sector 3 of the side whose signal is 1: block 2*(2*10+3)
		i = 0; n = 0;
		while (!irq && n < 300000000) begin
			@(posedge clk) n = n + 1;
			if (drq) begin cpu_rd(3, v); e = pat(46 + i / 512 + 4096 * d, (i % 512) / 2); if (v !== (i[0] ? e[15:8] : e[7:0])) bad = bad + 1; i = i + 1; end
		end
		cpu_rd(0, v);
		$display("drive %0d: status %h, %0d blocks asked for, %0d bytes, %0d wrong", d, v, blocks, i, bad);
		if (v[4] || blocks != 2 || i != 1024) bad = bad + 1;
	end
	if (bad == 0) $display("PASS"); else $display("FAIL"); $finish;
end
endmodule
