// SPDX-License-Identifier: GPL-3.0-or-later
// The Disk II with its clock enable against upstream's text on the gated clock, in lockstep (tb/de25/apple2_bench.sh disk).
// The enable changes on the falling edge, so upstream's gated clock has no extra pulse: the same edges reach both.
// A small host serves disk.hex: multi-block reads and single-block writes, which land in the image and are counted.
`timescale 1ns/1ps
module apple2_disk_tb;
localparam BLOCKS = 29;
reg clk = 0; always #35 clk = ~clk;
reg en = 1; wire gclk = clk & en;
reg reset = 1, ph0 = 0, dsel = 0, we = 0, mnt = 0; reg [15:0] a = 0; reg [7:0] d = 0;
reg ack = 0, bwr = 0; reg [13:0] baddr = 0; reg [7:0] bdout = 0;

wire [7:0] q0, q1, din0, din1; wire [9:0] tap0, tap1; wire [31:0] lba0, lba1; wire rd0, rd1, wr0, wr1; wire [5:0] cnt0, cnt1;
wire [48:0] two0, two1;       // drive 2, which has no disk
`define PORTS(n) .RESET(reset), .DD_RESET(reset), .PHASE_ZERO(ph0), .IO_SELECT(1'b0), .DEVICE_SELECT(dsel), .WE(we), .A(a), .D_IN(d), \
	.D_OUT(q``n), .D1_ACTIVE(tap``n[0]), .D2_ACTIVE(tap``n[1]), .D1_MOTOR_ON(tap``n[2]), .D2_MOTOR_ON(tap``n[3]), .D1_STEP(tap``n[4]), \
	.D2_STEP(tap``n[5]), .D1_TRACK0(tap``n[6]), .D2_TRACK0(tap``n[7]), .D1_IO(tap``n[8]), .D2_IO(tap``n[9]), .D1_WP(1'b0), .D2_WP(1'b0), \
	.SD_LBA0(lba``n), .SD_RD0(rd``n), .SD_WR0(wr``n), .SD_ACK0(ack), .SD_BUFF_DIN0(din``n), .SD_BLK_CNT0(cnt``n), \
	.SD_LBA1(two``n[31:0]), .SD_RD1(two``n[32]), .SD_WR1(two``n[33]), .SD_ACK1(1'b0), .SD_BUFF_DIN1(two``n[41:34]), \
	.SD_BLK_CNT1(two``n[47:42]), .SD_BUFF_ADDR(baddr), .SD_BUFF_DOUT(bdout), .SD_BUFF_WR(bwr), .IMG_MOUNTED0(mnt), .IMG_MOUNTED1(1'b0), \
	.IMG_READONLY(1'b0), .IMG_SIZE(64'd14848)
assign two0[48] = 0, two1[48] = 0;
old_disk_ii_woz u0(.CLK_14M(gclk), `PORTS(0));
`ifdef FAULT_CE
disk_ii_woz u1(.CLK_14M(clk), .CE(1'b1), `PORTS(1));
`else
disk_ii_woz u1(.CLK_14M(clk), .CE(en), `PORTS(1));
`endif

// compare just before each falling edge, where every input changes
integer bad = 0, high = 0, stops = 0; reg checking = 0;
always @(posedge clk) begin
	#30;
	if (checking && {q0, din0, tap0, lba0, rd0, wr0, cnt0, two0} !== {q1, din1, tap1, lba1, rd1, wr1, cnt1, two1}) begin
		bad = bad + 1;
		if (bad < 6) $display("FAIL %0t: q %h %h, tap %h %h, lba %h %h, rd %b %b, wr %b %b", $time, q0, q1, tap0, tap1, lba0, lba1, rd0, rd1, wr0, wr1);
	end
	if (q0[7] === 1'b1) high = high + 1;
	if (!en) stops = stops + 1;
end

// the enable: `stop` is the number of 1/256ths of the clocks that start a pause of 1 to 16 clocks
integer seed = 1977, stop = 0, pause = 0;
always @(negedge clk) begin
	if (pause != 0) pause = pause - 1;
	else if (($random(seed) & 255) < stop) pause = 1 + ($random(seed) & 15);
	en <= (pause == 0);
end

// the host, on the running clock; it moves only in clocks that both sides see, so a pause loses no byte
reg [7:0] img [0:BLOCKS*512-1];
integer blk, n, nb, reads = 0, writes = 0, changed = 0;
initial $readmemh("disk.hex", img);
task automatic tick(input integer c); begin while (c > 0) begin @(negedge clk); if (en) c = c - 1; end end endtask
always begin
	@(negedge clk);
	if (en && (rd0 === 1'b1 || wr0 === 1'b1) && !reset) begin
		blk = lba0; nb = rd0 ? cnt0 + 1 : 1;
		if (blk + nb > BLOCKS) nb = (blk < BLOCKS) ? BLOCKS - blk : 0;
		if (rd0) begin
			tick(20); ack <= 1; tick(4);
			for (n = 0; n < nb * 512; n = n + 1) begin baddr <= n; bdout <= img[blk*512 + n]; bwr <= 1; tick(1); bwr <= 0; tick(3); end
			reads = reads + 1;
		end else begin
			tick(20); ack <= 1; tick(4);
			for (n = 0; n < 512; n = n + 1) begin
				baddr <= n; tick(6);
				if (blk < BLOCKS) begin if (img[blk*512 + n] !== din0) changed = changed + 1; img[blk*512 + n] = din0; end
			end
			writes = writes + 1;
		end
		ack <= 0; tick(8);
	end
end

// the 6502's side: PHI0 is 7 clocks high in 14, a cycle is one access in the high half
always begin tick(7); ph0 <= 1; tick(7); ph0 <= 0; end
task io(input [3:0] r, input w, input [7:0] v);
	begin
		@(negedge ph0); tick(2); a <= {12'hC0E, r}; we <= w; d <= v; @(posedge ph0); dsel <= 1; @(negedge ph0); dsel <= 0; tick(1); we <= 0;
	end
endtask
task gap(input integer c); begin repeat (c) @(negedge ph0); end endtask
integer i;
initial begin
	repeat (20) @(negedge clk);
	reset <= 0;
	repeat (4) @(negedge clk);
	checking = 1; mnt <= 1;
	gap(12000);                                     // the header scan and the first track, without pauses
	io(4'hA, 0, 0); io(4'hE, 0, 0); io(4'h9, 0, 0); // drive 1, read, motor on
	stop = 6;
	repeat (3000) begin io(4'hC, 0, 0); gap(2); end
	io(4'h1, 0, 0); gap(3000); io(4'h3, 0, 0); io(4'h0, 0, 0); gap(3000); io(4'h2, 0, 0); gap(2000);   // the head to track 0.75 or so
	io(4'h5, 0, 0); gap(3000); io(4'h4, 0, 0); gap(12000);
	repeat (2000) begin io(4'hC, 0, 0); gap(2); end
	io(4'hD, 0, 0); io(4'hF, 1, 8'hFF);             // write: a byte every 32 cycles
	for (i = 0; i < 300; i = i + 1) begin io(4'hD, 1, 8'h80 | i); io(4'hC, 0, 0); gap(30); end
	io(4'hE, 0, 0); io(4'hC, 0, 0);
	io(4'h3, 0, 0); gap(3000); io(4'h1, 0, 0); io(4'h2, 0, 0); gap(3000); io(4'h0, 0, 0); gap(20000);  // away: the track is saved
	repeat (500) begin io(4'hC, 0, 0); gap(2); end
	mnt <= 0; gap(2000); mnt <= 1; gap(12000);      // a swap
	reset <= 1; gap(20); reset <= 0; gap(3000);
	if (reads < 4 || writes < 1 || changed < 100 || high < 1000 || stops < 1000) begin
		bad = bad + 1;
		$display("FAIL the bench did not do its work: %0d reads, %0d block writes, %0d bytes changed, %0d clocks of data, %0d stopped", reads, writes, changed, high, stops);
	end
	if (bad == 0) $display("PASS %0d reads, %0d block writes, %0d bytes changed, %0d clocks stopped", reads, writes, changed, stops);
	$finish;
end
endmodule
