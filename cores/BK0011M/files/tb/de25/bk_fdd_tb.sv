// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/fdd/fdd4.v's DE25 text (dut) beside upstream's (fdd4_ref), each with its own small host (tb/de25/bk_fdd.sh). The clock is 3 MHz,
// so a 64 us word is 192 clocks; the script scales the 175 ms limit with it. The host looks at the block number when it
// starts, as Main does, and a block takes WAIT clocks to begin and 384 (128 us) to arrive.
`timescale 1ns/1ps
module bk_fdd_host
(
	input clk, input integer wait_clk, input [31:0] sd_lba, input [3:0] sd_rd, sd_wr, input [15:0] sd_buff_din,
	output reg [3:0] sd_ack = 0, output reg [7:0] sd_buff_addr = 0, output reg [15:0] sd_buff_dout = 0, output reg sd_buff_wr = 0
);
reg [15:0] img [0:4*1600*256-1];                  // four disks of 1600 blocks
reg [31:0] lba; reg [3:0] rd, wr; integer i, n, blocks = 0, moved = 0;
reg [31:0] lba0;
initial for (i = 0; i < 4*1600*256; i = i + 1) img[i] = {i[23:16], 8'd0} ^ (i[15:0] * 16'h9E37) ^ 16'h1234;
function integer drv(input [3:0] s); drv = s[1] ? 1 : s[2] ? 2 : s[3] ? 3 : 0; endfunction
initial forever begin
	@(posedge clk);
	if (sd_rd | sd_wr) begin
		rd = sd_rd; wr = sd_wr; lba0 = sd_lba;
		for (n = 0; n < wait_clk && (sd_rd | sd_wr); n = n + 1) @(posedge clk);
		if (sd_rd | sd_wr) begin                       // withdrawn: nothing to do
			if (sd_lba !== lba0 || sd_rd !== rd || sd_wr !== wr) moved = moved + 1;
			lba = sd_lba; rd = sd_rd; wr = sd_wr;
			sd_ack <= rd | wr;
			repeat (4) @(posedge clk);
			for (n = 0; n < 256; n = n + 1) begin
				sd_buff_addr <= n[7:0];
				if (rd) begin
					sd_buff_dout <= img[(drv(rd)*1600 + lba)*256 + n]; sd_buff_wr <= 1;
					@(posedge clk); sd_buff_wr <= 0;
					if (n[0]) @(posedge clk);
				end else begin
					repeat (3) @(posedge clk);
					img[(drv(wr)*1600 + lba)*256 + n] = sd_buff_din;
				end
			end
			repeat (2) @(posedge clk);
			sd_ack <= 0; blocks = blocks + 1;
			repeat (4) @(posedge clk);
		end
	end
end
endmodule

module bk_fdd_tb;
reg clk = 0; always #166 clk = ~clk;
integer wait_clk = 1000;
reg  [15:0] din = 0; reg wr = 0, motor = 0, step = 0, dir = 1, head = 0; reg [1:0] drive = 0;
reg  [3:0] mount = 4'b0011;

`define SIDE(M, S) \
	wire [15:0] S``_q; wire S``_valid, S``_sync, S``_crc, S``_rdy, S``_tr0, S``_ind; \
	wire [31:0] S``_lba; wire [3:0] S``_rd, S``_wr, S``_ack; wire [7:0] S``_a; wire [15:0] S``_o, S``_i; wire S``_we; \
	M #(.CLK_HZ(3000000)) S(.clk(clk), .rst(1'b0), .data_in(din), .data_out(S``_q), .write(wr), .drive(drive), .motor(motor), \
		.step(step), .dir(dir), .head(head), .valid(S``_valid), .sync(S``_sync), .crc_ok(S``_crc), .rdy(S``_rdy), .tr0(S``_tr0), \
		.ind(S``_ind), .mount_dsk(mount), .wprot_dsk(4'd0), .sd_lba(S``_lba), .sd_rd(S``_rd), .sd_wr(S``_wr), .sd_ack(S``_ack), \
		.sd_buff_addr(S``_a), .sd_buff_dout(S``_o), .sd_buff_din(S``_i), .sd_buff_wr(S``_we)); \
	bk_fdd_host S``_host(.clk(clk), .wait_clk(wait_clk), .sd_lba(S``_lba), .sd_rd(S``_rd), .sd_wr(S``_wr), .sd_buff_din(S``_i), \
		.sd_ack(S``_ack), .sd_buff_addr(S``_a), .sd_buff_dout(S``_o), .sd_buff_wr(S``_we));
`SIDE(fdd4, dut)
`SIDE(fdd4_ref, ref_)

integer bad = 0, diff = 0, clocks = 0, same_on = 0;
task fail(input [8*60-1:0] s); begin
	bad = bad + 1; if (bad < 12) $display("  %0s at %0t", s, $time);
	if ($test$plusargs("STOP")) begin $display("FAIL bk_fdd: stopped at the first"); $finish; end
end endtask
always @(posedge clk) if (same_on) begin
	clocks = clocks + 1;
	if ({dut_q, dut_valid, dut_sync, dut_crc, dut_rdy, dut_tr0, dut_ind} !== {ref__q, ref__valid, ref__sync, ref__crc, ref__rdy, ref__tr0, ref__ind}) begin
		diff = diff + 1; if (diff < 4) $display("  outputs differ at %0t: word %h", $time, dut.word_sectr);
	end
end

// one sector of the dut read as the BK does: a word at each rise of valid, then the CRC bit. good: every word is the image's.
integer w, good, crc, held; reg [31:0] want_lba; reg [15:0] v, x;
task sector; begin
	@(posedge clk); while (!(dut.word_sectr == 9'h1C && dut_valid)) @(posedge clk);
	want_lba = (dut.no_trk * 2 + head) * 10 + dut.no_sec; good = 1; held = 0;
	while (dut.word_sectr != 9'h31) begin @(posedge clk); held = held + dut.hold; end
	for (w = 0; w < 256; w = w + 1) begin
		while (!dut_valid) @(posedge clk);
		repeat (12) @(posedge clk);             // 4 us after TR; the word is there 5 clocks after it, 0.05 us at 96 MHz
		v = dut_q; x = dut_host.img[(drive*1600 + want_lba)*256 + w];
		if ({v[7:0], v[15:8]} !== x) good = 0;
		while (dut_valid) @(posedge clk);
	end
	while (!dut_valid) @(posedge clk);
	crc = dut_crc;
end endtask
// the same on upstream's side, for the control
integer rw, rgood, rcrc, rlate = 0;        // rlate: sectors with wrong words and a good CRC
 reg [31:0] rlba;
task ref_sector; begin
	@(posedge clk); while (!(ref_.word_sectr == 9'h1C && ref__valid)) @(posedge clk);
	rlba = (ref_.no_trk * 2 + head) * 10 + ref_.no_sec; rgood = 1;
	while (ref_.word_sectr != 9'h31) @(posedge clk);
	for (rw = 0; rw < 256; rw = rw + 1) begin
		while (!ref__valid) @(posedge clk);
		repeat (12) @(posedge clk);
		if ({ref__q[7:0], ref__q[15:8]} !== ref__host.img[(drive*1600 + rlba)*256 + rw]) rgood = 0;
		while (ref__valid) @(posedge clk);
	end
	while (!ref__valid) @(posedge clk);
	rcrc = ref__crc; if (!rgood && rcrc) rlate = rlate + 1;
end endtask
task cpu_write(input [15:0] d); begin       // one word at the next TR
	while (dut_valid) @(posedge clk); while (!dut_valid) @(posedge clk);
	din <= d; wr <= 1; @(posedge clk); wr <= 0; @(posedge clk);
end endtask
task pulse_step(input d); begin dir <= d; @(posedge clk); step <= 1; @(posedge clk); step <= 0; repeat (600) @(posedge clk); end endtask

// a sector written as the disk ROM does it (163154-163234): the mark in word 0x2E, the first two words in 0x2F and 0x30
integer wheld = 0, blkw;
always @(posedge clk) if (dut.hold && dut.cap_data) wheld = wheld + 1;
task write_sector(input [15:0] d0); begin : ws
	integer q;
	@(posedge clk); while (dut.word_sectr != 9'h2E) @(posedge clk);
	blkw = (drive * 80 + dut.no_trk) * 20 + head * 10 + dut.no_sec;
	cpu_write(16'hFBA1);
	if (dut.word_sectr != 9'h2E) fail("bench: the mark is not in word 2E");
	for (q = 0; q < 256; q = q + 1) cpu_write(d0 + q);
end endtask
task check_image(input integer b, input [15:0] d0); begin : ci
	integer q, e;
	e = 0; for (q = 0; q < 256; q = q + 1) if (dut_host.img[b*256 + q] !== d0 + q) e = e + 1;
	if (e != 0) fail("a written sector is wrong in the image");
end endtask

integer k, blk, b0, b1, b2; reg [15:0] old0;
initial begin
	repeat (50) @(posedge clk); motor <= 1;
	// 1. in time (0.33 ms to begin): the two agree on every clock, over a revolution, steps, heads and drives
	same_on = 1;
	for (k = 0; k < 12; k = k + 1) begin sector; if (!good || !crc || held) fail("in time"); end
	pulse_step(1); sector; if (!good || !crc) fail("after a step");
	head <= 1;     sector; if (!good || !crc) fail("after a head change");
	drive <= 1;    sector; if (!good || !crc) fail("after a drive change");
	// a sector written and read back, in time
	@(posedge clk); while (!(dut.word_sectr == 9'h2F)) @(posedge clk);
	cpu_write(16'hFBA1); for (k = 0; k < 256; k = k + 1) cpu_write(16'hC000 + k);
	blk = (dut.no_trk * 2 + head) * 10 + dut.no_sec;
	repeat (6000) @(posedge clk);
	if (dut_host.img[(1600 + blk)*256] !== 16'hC000 || dut_host.img[(1600 + blk)*256 + 255] !== 16'hC0FF) fail("write");
	for (k = 0; k < 11; k = k + 1) begin sector; if (!good || !crc) fail("read back"); end
	same_on = 0;
	if (diff) fail("the two texts differ while every block is in time");
	// 2. late by 0.1, 0.7 and 19 ms: held, right, and upstream's text wrong with a good CRC
	for (k = 0; k < 3; k = k + 1) begin
		wait_clk = k == 0 ? 3950 : k == 1 ? 5700 : 60000;
		rlate = 0;
		fork begin sector; sector; end begin ref_sector; ref_sector; end join
		if (!good || !crc) fail("late block");
		if (k > 0 && !held) fail("late block: the disk was not held");
		if (k > 0 && rlate == 0) fail("control: upstream's text reads a late block right");
	end
	// 3. a step and motor-off with a request open: the open one is finished, the next sector is right
	@(posedge clk); while (!dut_rd) @(posedge clk);
	pulse_step(0); sector; if (!good || !crc) fail("a step with a request open");
	while (!dut_rd) @(posedge clk);
	motor <= 0; repeat (2000) @(posedge clk); if (!dut_rd) fail("motor off withdrew the request");
	motor <= 1; sector; if (!good || !crc) fail("motor off with a request open");
	// 4. a write, and the next sector's read behind it, with a slow host
	wait_clk = 12000;
	@(posedge clk); while (!(dut.word_sectr == 9'h2F)) @(posedge clk);
	cpu_write(16'hFBA1); for (k = 0; k < 256; k = k + 1) cpu_write(16'hA000 + k);
	blk = (dut.no_trk * 2 + head) * 10 + dut.no_sec;
	sector; if (!good || !crc) fail("the read behind a write");
	if (dut_host.img[(1600 + blk)*256 + 9] !== 16'hA009) fail("slow write");
	// 5. no answer for longer than the limit: that sector fails its CRC, the next one is right
	wait_clk = 1200000;
	sector; if (crc) fail("a sector without its block has a good CRC");
	wait_clk = 1000;
	repeat (1200000) @(posedge clk);
	sector; sector; if (!good || !crc) fail("after the limit");
	// 6. three sectors written in a row, the host slower than the 52 words (9984 clocks) between two of them
	repeat (20000) @(posedge clk);
	wait_clk = 14000; wheld = 0;
	write_sector(16'h8000); b0 = blkw; write_sector(16'h9000); b1 = blkw; write_sector(16'hA800); b2 = blkw;
	if (wheld == 0) fail("writes in a row: the disk was not held");
	repeat (60000) @(posedge clk);
	check_image(b0, 16'h8000); check_image(b1, 16'h9000); check_image(b2, 16'hA800);
	// 7. the same with a transfer running at the gate: the host starts just before the next mark
	wait_clk = 9700; wheld = 0;
	write_sector(16'h4000); b0 = blkw; write_sector(16'h5000); b1 = blkw;
	if (wheld == 0) fail("a transfer at the gate: the disk was not held");
	repeat (60000) @(posedge clk);
	check_image(b0, 16'h4000); check_image(b1, 16'h5000);
	// 8. a host slower than the write's limit: the waiting block stays whole, the next one is not taken and fails its CRC
	wait_clk = 1200000;
	write_sector(16'h6000); b0 = blkw; write_sector(16'h7000); b1 = blkw; old0 = dut_host.img[b1*256];
	while (!(dut.word_sectr == 9'h131 && dut_valid)) @(posedge clk);
	if (dut_crc) fail("a sector that was not taken has a good CRC");
	wait_clk = 1000; repeat (60000) @(posedge clk);
	check_image(b0, 16'h6000);
	if (dut_host.img[b1*256] !== old0 || old0 === 16'h7000) fail("a sector that was not taken is in the image");
	if (dut_host.moved) fail("the request changed while it was open");
	if (bad == 0 && clocks > 100000) $display("PASS bk_fdd: %0d clocks equal, %0d blocks", clocks, dut_host.blocks);
	else $display("FAIL bk_fdd: %0d", bad);
	$finish;
end
initial begin #(64'd20000000000); $display("FAIL bk_fdd: no end"); $finish; end
endmodule
