// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/apple2_disk/floppy_track.sv, the Pravetz drive's track buffer, with a slow host: no valid nibble while a track loads, a load
// that the head has left starts again at the next block, and a changed track is saved whole before the next one comes in.
`timescale 1ns/1ns
module oric_trk_tb;
localparam TSIZE = 13*512, TRACKS = 12;
reg clk = 0; always #5 clk = ~clk;
reg reset = 1, ack = 0, bwr = 0, change = 0, active = 1, we = 0;
reg [8:0] baddr = 0; reg [7:0] bdout = 0, di = 0; reg [5:0] track = 0; reg [12:0] ra = 0;
wire [31:0] lba; wire rd, wr, ready, busy; wire [7:0] bdin, q;
floppy_track dut(.clk(clk), .reset(reset), .sd_lba(lba), .sd_rd(rd), .sd_wr(wr), .sd_ack(ack), .sd_buff_addr(baddr), .sd_buff_dout(bdout),
	.sd_buff_din(bdin), .sd_buff_wr(bwr), .change(change), .mount(1'b1), .track(track), .ready(ready), .active(active),
	.ram_addr(ra), .ram_do(q), .ram_di(di), .ram_we(we), .busy(busy));

reg [7:0] img[0:TRACKS*TSIZE-1];
integer i, m, errs = 0, nrd = 0, nwr = 0, base;
function [7:0] pat(input integer t, input integer p); pat = 8'h80 | 8'(t*37 + p*5 + (p >> 7)); endfunction
initial for (i = 0; i < TRACKS*TSIZE; i = i + 1) img[i] = pat(i/TSIZE, i%TSIZE);
task fail(input [8*40-1:0] s); begin errs = errs + 1; if (errs < 8) $display("FAIL %0s at %0t: track %0d, %0d reads, %0d writes", s, $time, track, nrd, nwr); end endtask

// the host: a block a request
integer k, l; reg dir;
initial forever begin
	@(posedge clk);
	if (rd | wr) begin
		dir = wr; if (dir) nwr = nwr + 1; else nrd = nrd + 1;
		repeat (400) @(posedge clk);
		l = lba*512; ack <= 1; repeat (10) @(posedge clk);
		for (k = 0; k < 512; k = k + 1) begin
			baddr <= k; bdout <= img[l + k];
			repeat (3) @(posedge clk);
			if (dir) img[l + k] = bdin; else bwr <= 1;
			@(posedge clk) bwr <= 0;
		end
		repeat (10) @(posedge clk); ack <= 0;
	end
end
always @(negedge clk) if (!reset && busy === 1'b1 && q !== 8'h00) fail("a nibble while the track loads");

task idle; begin repeat (8) @(posedge clk); while (busy) @(posedge clk); repeat (8) @(posedge clk); end endtask
task look(input integer t, input integer add);  // the buffer holds track t, with add in its first 300 bytes
	begin for (i = 0; i < TSIZE; i = i + 7) begin
		ra <= i; repeat (3) @(posedge clk);
		if (q !== (pat(t, i) ^ (i < 300 ? 8'(add) : 8'd0))) fail("wrong byte in the buffer");
	end end
endtask
task change_track(input integer add);           // as drive_ii writes: only while the buffer is not busy
	begin for (i = 0; i < 300; i = i + 1) begin ra <= i; di <= pat(track, i) ^ 8'(add); we <= ~busy; @(posedge clk) we <= 0; @(posedge clk); end end
endtask
task disk(input integer t, input integer add);
	for (i = 0; i < TSIZE; i = i + 1) if (img[t*TSIZE + i] !== (pat(t, i) ^ (i < 300 ? 8'(add) : 8'd0))) fail("wrong byte on the disk");
endtask
initial begin
	repeat (20) @(posedge clk); reset <= 0;
	repeat (20) @(posedge clk); change <= 1;
	idle; if (nrd != 13) fail("mount: 13 blocks expected"); look(0, 0);
	base = nrd; track <= 1; idle; if (nrd - base != 13) fail("one step: 13 blocks expected"); look(1, 0);
	// a long seek, a step every 4500 clocks: after the last step the wanted track, and at most a block asked for just then
	for (m = 2; m <= 6; m = m + 1) begin track <= m; base = nrd; repeat (4500) @(posedge clk); end
	idle; if (nrd - base > 14) fail("a track the head has left was read whole"); look(6, 0);
	// a write, then a seek that goes on during the save
	change_track(8'h15); base = nrd; nwr = 0;
	track <= 7; repeat (9000) @(posedge clk); track <= 8;
	idle; if (nwr != 13 || nrd - base != 13) fail("13 blocks saved, 13 loaded"); disk(6, 8'h15); look(8, 0);
	// a write, then the motor stops; the drive comes back during the save
	change_track(8'h2A); nwr = 0; active <= 0; repeat (9000) @(posedge clk); active <= 1;
	idle; if (nwr != 13) fail("motor off: 13 blocks saved"); disk(8, 8'h2A); disk(7, 0); look(8, 8'h2A);
	if (errs == 0) $display("PASS %0d blocks read", nrd); else $display("FAIL %0d errors", errs);
	$finish;
end
initial begin #60_000_000; $display("FAIL: no end"); $finish; end
endmodule
