// SPDX-License-Identifier: GPL-3.0-or-later
// Three benches for tb/de25/ep_unit.sh, each a top module of its own:
//   ep_audio_tb   Dave as the DE25 build reads it in step with the DE10's text: both channels and both interrupts at every clock
//   ep_fdd_tb     the floppy controller, the same way, with a host behind it; and its block number holds from request to answer;
//                 then reads that follow a Force Interrupt while the host is slow: the bytes must be the new sector's
//   ep_ram_tb     the ROM's and the video RAM's forms on a model of altera_syncram: contents, and one clock from address to data
`timescale 1ns/1ps
module ep_audio_tb;
parameter integer N = 4000000, SEED = 1;
reg clock = 0; always #5 clock = ~clock;
reg cecpu = 0, ceaud = 0, power = 0, reset = 0, iorq = 1, wr = 1; reg [7:0] a = 0, d = 0;
wire irq0, irq1, u0, u1; wire [8:0] l, r, ul, ur;
audio    dut(.clock(clock), .cecpu(cecpu), .ceaud(ceaud), .power(power), .reset(reset), .iorq(iorq), .wr(wr), .d(d), .a(a),
	.irq0(irq0), .irq1(irq1), .r(r), .l(l));
audio_up up (.clock(clock), .cecpu(cecpu), .ceaud(ceaud), .power(power), .reset(reset), .iorq(iorq), .wr(wr), .d(d), .a(a),
	.irq0(u0), .irq1(u1), .r(ur), .l(ul));
integer n = 0, bad = 0, seed = SEED, per = 128, edges = 0, moves = 0; reg [8:0] lq = 0; reg nq = 0;
always @(negedge clock) begin
	n = n + 1;
	if (n > 40 && (l !== ul || r !== ur || irq0 !== u0 || irq1 !== u1)) begin
		bad = bad + 1; if (bad < 6) $display("BENCH clock %0d: l %h %h, r %h %h", n, l, ul, r, ur);
	end
	if (l != lq) moves = moves + 1;
	lq = l; if (up.nClk && !nq) edges = edges + 1; nq = up.nClk;
	if (n == 20) power = 1;
	if (n == 30) reset = 1;
	// ep.v never raises the two enables in one clock
	if (n % 200000 == 0) per = n / 200000 % 4 == 0 ? 128 : n / 200000 % 4 == 1 ? 4 : n / 200000 % 4 == 2 ? 2 : 32;
	ceaud = n % per == 0;
	cecpu = n % 2 == 1;
	if (cecpu && n % 512 < 2) begin
		{iorq, wr} = 2'b00; a = 8'hA0 + $unsigned($random(seed)) % 16; d = $random(seed);
		if (a == 8'hA0 || a == 8'hA2 || a == 8'hA4) d = d % 16;                    // short periods
		if (a == 8'hA1 || a == 8'hA3 || a == 8'hA5) d = d & 8'hF0;
		if (a == 8'hA7) d = $unsigned($random(seed)) % 4 == 0 ? d & 8'h1F : 0;     // sync now and then
	end else {iorq, wr} = 2'b11;
	if (n == N) begin
		if (bad == 0 && edges > 1000 && moves > 1000) $display("PASS ep_audio: %0d clocks, %0d noise clocks, %0d steps of the left channel", n, edges, moves);
		else $display("FAIL ep_audio: %0d clocks differ, %0d noise clocks, %0d steps", bad, edges, moves);
		$finish;
	end
end
endmodule

module ep_fdd_tb;
parameter integer N = 120, SEED = 1;
reg clk = 0; always #5 clk = ~clk;
reg [1:0] dv = 0; reg ce = 0;
always @(negedge clk) begin dv = dv + 1; ce = dv == 0; end
reg reset = 1, io_en = 0, rd = 0, wr = 0, side = 0, mnt = 0, ack = 0, bwr = 0; reg [1:0] addr = 0; reg [7:0] din = 0, bdo = 0; reg [8:0] ba = 0;
wire [7:0] q, uq, bdi, ubdi; wire drq, udrq, irq, uirq, busy, ubusy, rdy, urdy, chg, uchg, srd, usrd, swr, uswr; wire [31:0] lba, ulba;
`define EP_FDD(M, X, Q, DRQ, IRQ, BUSY, RDY, CHG, LBA, SRD, SWR, BDI) \
M #(.CLK_EN(16'd32)) X(.clk_sys(clk), .ce(ce), .reset(reset), .io_en(io_en), .rd(rd), .wr(wr), .addr(addr), .din(din), .dout(Q), .drq(DRQ), \
	.intrq(IRQ), .busy(BUSY), .wp(1'b0), .size_code(3'd2), .layout(1'b0), .side(side), .ready(1'b1), .ready_n(RDY), .disk_change_n(CHG), \
	.disk_change_reset_n(1'b1), .img_mounted(mnt), .img_size(21'd737280), .prepare(), .sd_lba(LBA), .sd_rd(SRD), .sd_wr(SWR), .sd_ack(ack), \
	.sd_buff_addr(ba), .sd_buff_dout(bdo), .sd_buff_din(BDI), .sd_buff_wr(bwr));
`EP_FDD(wd17xx, dut, q, drq, irq, busy, rdy, chg, lba, srd, swr, bdi)
`EP_FDD(wd17xx_up, up, uq, udrq, uirq, ubusy, urdy, uchg, ulba, usrd, uswr, ubdi)
integer slow = 0, stale = 0, abandoned = 0, bad = 0, moved = 0, seen = 0, stops = 0, reads = 0, writes = 0, seed = SEED, i, k, r; reg [31:0] at = 0; reg rq = 0, on = 0;
always @(negedge clk) if (on) begin
	if (drq !== udrq || irq !== uirq || busy !== ubusy || rdy !== urdy || chg !== uchg || srd !== usrd || swr !== uswr ||
		(rd && q !== uq) || (ack && !bwr && bdi !== ubdi)) begin bad = bad + 1; if (bad < 6) $display("BENCH differs at %0t", $time); end
	if ((srd | swr) && !rq) begin at = lba; if (lba !== ulba) begin bad = bad + 1; $display("BENCH block %h, wanted %h", lba, ulba); end end
	if (srd | swr) begin if (lba !== at) moved = moved + 1; if (ulba !== at) seen = seen + 1; end
	rq = srd | swr;
end
// the host: answers after a while, moves 512 bytes
reg [7:0] disk [0:737279];
initial begin
	for (i = 0; i < 737280; i = i + 1) disk[i] = i * 7 + (i >> 9);
	forever begin
		@(negedge clk);
		if (srd | swr) begin : serve
			reg w; reg [31:0] b;
			w = swr; repeat (slow + 40 + $unsigned($random(seed)) % 400) @(negedge clk);
			b = lba; ack = 1; repeat (12) @(negedge clk);
			for (k = 0; k < 512; k = k + 1) begin
				ba = k; if (!w) begin bdo = disk[(b * 512 + k) % 737280]; bwr = 1; end
				@(negedge clk); bwr = 0; repeat (3) @(negedge clk);
				if (w) disk[(b * 512 + k) % 737280] = bdi;
			end
			if (w) writes = writes + 1; else reads = reads + 1;
			repeat (8) @(negedge clk); ack = 0; repeat (40) @(negedge clk);
		end
	end
end
task put(input [1:0] x, input [7:0] v); begin @(negedge clk); addr = x; din = v; io_en = 1; wr = 1; repeat (16) @(negedge clk); io_en = 0; wr = 0; repeat (16) @(negedge clk); end endtask
task get(input [1:0] x); begin @(negedge clk); addr = x; io_en = 1; rd = 1; repeat (16) @(negedge clk); io_en = 0; rd = 0; repeat (16) @(negedge clk); end endtask
// a read, D0 before the answer, another sector: the new command asks for its block about 4200 clocks after the first
task abandon(input integer wait_, input [7:0] trk, input [3:0] s0, input [3:0] s1); integer j, x; begin
	slow = wait_; side = 0;
	put(3, trk); put(0, 8'h18); for (x = 0; x < 20000 && busy; x = x + 1) @(negedge clk);
	put(2, s0); put(0, 8'h88); wait (srd); put(0, 8'hD0); if (srd) abandoned = abandoned + 1;
	put(2, s1); put(0, 8'h88);
	for (j = 0; j < 512; j = j + 1) begin
		for (x = 0; x < 40000 && !drq; x = x + 1) @(negedge clk);
		@(negedge clk); addr = 3; io_en = 1; rd = 1; repeat (8) @(negedge clk);
		if (!drq || q !== disk[(trk * 18 + s1 - 1) * 512 + j]) stale = stale + 1;
		repeat (8) @(negedge clk); io_en = 0; rd = 0; repeat (16) @(negedge clk);
	end
	for (x = 0; x < 40000 && busy; x = x + 1) @(negedge clk);
	get(0); slow = 0; repeat (20000) @(negedge clk);
end endtask
integer t;
initial begin
	repeat (20) @(negedge clk); mnt = 1; repeat (8) @(negedge clk); mnt = 0; repeat (8) @(negedge clk); reset = 0; on = 1; repeat (40) @(negedge clk);
	put(0, 8'h08);
	for (t = 0; t < N; t = t + 1) begin : one
		reg c;
		repeat (400) @(negedge clk);
		put(3, $unsigned($random(seed)) % 80); put(0, 8'h18);                       // seek
		for (r = 0; r < 4000 && busy; r = r + 1) @(negedge clk);
		repeat (200) @(negedge clk);
		c = $random(seed); side = $random(seed);
		put(2, 1 + $unsigned($random(seed)) % 9); put(0, c ? 8'hA8 : t % 7 == 0 ? 8'h98 : t % 11 == 0 ? 8'hC8 : 8'h88);
		for (r = 0; r < 2000000 && busy; r = r + 1) begin   // up to 9 sectors of 36,000 clocks
			if (drq) begin if (c) put(3, $random(seed)); else get(3); end
			else @(negedge clk);
			if ((srd | swr) && $unsigned($random(seed)) % 64 == 0) side = ~side;    // a program may do this at any time
			if ($unsigned($random(seed)) % 60000 == 0) begin stops = stops + 1; put(2, $random(seed)); put(0, 8'hD0); end
		end
		if (busy) put(0, 8'hD0);
		get(0);
	end
	// the DE10's text goes its own way here: it takes the old block's bytes. First a host that has not begun, then one in the transfer
	on = 0; repeat (20000) @(negedge clk);
	abandon(12000, 40, 1, 2); abandon(3000, 41, 9, 3);
	if (stale || abandoned != 2) $display("BENCH after Force Interrupt: %0d bytes wrong, %0d of 2 requests abandoned", stale, abandoned);
	if (stale == 0 && abandoned == 2 && bad == 0 && moved == 0 && seen > 0 && reads > N / 4 && writes > N / 8 && stops > 3)
		$display("PASS ep_fdd: %0d blocks read, %0d written, %0d commands stopped, the DE10's block number moved under a request in %0d clocks, this one never", reads, writes, stops, seen);
	else $display("FAIL ep_fdd: %0d stale bytes, %0d differences, moved %0d, DE10's moved %0d, %0d read, %0d written", stale, bad, moved, seen, reads, writes);
	$finish;
end
initial begin #(64'd4_000_000_000); $display("FAIL ep_fdd: no end"); $finish; end
endmodule

module ep_ram_tb;
reg clk = 0, clk2 = 0; always #5 clk = ~clk; always #8.8 clk2 = ~clk2;
reg [16:0] ra = 0, r1 = 0; wire [7:0] qr;
reg [15:0] wa = 0, va = 0; reg [7:0] d = 0; reg we = 0; wire [7:0] qv;
rom #(128) rom8(clk, ra, qr);
dprs #(64) dpr(clk2, va, qv, clk, wa, d, we);
reg [7:0] sh [0:65535]; integer i, n, bad = 0, seed = 1; reg [7:0] want;
initial begin
	for (i = 0; i < 65536; i = i + 1) sh[i] = 0;
	for (n = 0; n < 100000; n = n + 1) begin
		@(negedge clk); ra = $random(seed); wa = $random(seed); if (n < 50000) wa = wa % 256; d = $random(seed); we = $random(seed);
		@(posedge clk); r1 = ra; if (we) sh[wa] = d;
		@(negedge clk) we = 0;
		if (qr !== (r1 * 32'd40503 + 32'd1443) % 256) bad = bad + 1;            // the model's pattern for a memory with contents
		if (n % 4 == 0) begin                                                  // the video side, with the writer at rest
			@(negedge clk2); va = $random(seed); if (n < 50000) va = va % 256; want = sh[va];
			@(posedge clk2); @(negedge clk2); if (qv !== want) bad = bad + 1;
		end
	end
	$display("%s ep_ram: %0d reads, %0d wrong", bad ? "FAIL" : "PASS", n, bad);
	$finish;
end
endmodule
