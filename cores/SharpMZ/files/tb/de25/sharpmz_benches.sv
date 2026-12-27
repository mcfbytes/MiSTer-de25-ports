// SPDX-License-Identifier: GPL-3.0-or-later
// The benches of tb/de25/sharpmz_benches.sh: sharpmz_ram_tb (the RAM beside upstream's model), sharpmz_fdc_tb (floppy
// requests with a late host and interrupted commands) and sharpmz_tape_tb (the tape buffer over a slow DDR).
`timescale 1ns/1ps

module ram_pair #(parameter AW = 8, CONTENTS = 0, NAME = "") (input clk, input stop);
reg           ea = 0, eb = 0, wa = 0, wb = 0;
reg  [AW-1:0] aa = 0, ab = 0;
reg     [7:0] da = 0, db = 0;
wire    [7:0] qa, qb, ra, rb;
sharpmz_a5_tdp #(.AW(AW), .DW(8), .CONTENTS(CONTENTS)) dut(.clk(clk), .en_a(ea), .addr_a(aa), .d_a(da), .we_a(wa), .q_a(qa),
	.en_b(eb), .addr_b(ab), .d_b(db), .we_b(wb), .q_b(qb));
dpram #(.init_file(NAME), .widthad_a(AW), .widthad_b(AW)) ref_(.clock_a(clk), .clocken_a(ea), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(ra),
	.clock_b(clk), .clocken_b(eb), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(rb));
integer n = 0, bad = 0, seen = 0, i;
initial begin                                       // the contents first, before anything is written
	#1 for (i = 0; i < 1 << AW; i = i + 1) if (dut.mem[i] !== ref_.mem[i]) bad = bad + 1;
	if (bad) $display("FAIL contents %0d: %0d words differ", CONTENTS, bad);
end
always @(negedge clk) if (!stop) begin
	n = n + 1; seen = seen + (ea & eb);
	if (n > 40 && (qa !== ra || qb !== rb)) bad = bad + 1;
	ea = n < 8 || ($random & 3) == 0; eb = n < 8 || ($random & 3) != 0;
	aa = $random; ab = ($random & 1) ? aa + 1 : $random; da = $random; db = $random; wa = $random; wb = $random;
	if (ab == aa) ab = ab ^ 1;                      // the same byte in one clock is "don't care" upstream too
end
endmodule

module sharpmz_ram_tb;
reg clk = 0, stop = 0; always #5 clk = ~clk;
ram_pair #(7)                                 r0(clk, stop);
ram_pair #(16, 1, "HEXDIR/combined_mainmemory") r1(clk, stop);
ram_pair #(17, 2, "HEXDIR/combined_mrom")     r2(clk, stop);
ram_pair #(15, 3, "HEXDIR/combined_cgrom")    r3(clk, stop);
ram_pair #(13, 4, "HEXDIR/combined_keymap")   r4(clk, stop);
ram_pair #(9,  5, "HEXDIR/ascii_conv")        r5(clk, stop);
integer bad;
initial begin
	repeat (200000) @(posedge clk); stop = 1; repeat (2) @(posedge clk);
	bad = r0.bad + r1.bad + r2.bad + r3.bad + r4.bad + r5.bad;
	if (bad || !r0.seen) $display("FAIL sharpmz_ram: %0d differences", bad); else $display("PASS sharpmz_ram: 6 RAMs, %0d clocks", r0.n);
	$finish;
end
endmodule

module sharpmz_fdc_tb;
reg clk = 0; always #5 clk = ~clk;
reg [1:0] cediv = 0; reg cpu = 0;
wire        prepare;
wire        ce = cpu | prepare;                     // as mz_fdc.sv
always @(posedge clk) begin cediv <= cediv + 1'd1; cpu <= (cediv == 0); end

reg         reset = 1, io_en = 0, rd = 0, wr = 0, side = 0, mounted = 0, ack = 0, bwr = 0;
reg   [1:0] addr = 0;
reg   [7:0] din = 0, bdout = 0;
reg   [8:0] baddr = 0;
wire  [7:0] dout, bdin;
wire [31:0] lba;
wire        sd_rd, sd_wr, drq, busy, intrq;
wd1793 #(.RWMODE(1), .EDSK(1)) dut(.clk_sys(clk), .ce(ce), .reset(reset), .io_en(io_en), .rd(rd), .wr(wr), .addr(addr), .din(din), .dout(dout),
	.drq(drq), .intrq(intrq), .busy(busy), .wp(1'b0), .crc_report(1'b0), .fmt_wp(), .size_code(3'd4), .layout(1'b0), .side(side), .ready(1'b1),
	.img_mounted(mounted), .img_size(21'd819200), .img_size_id(24'd819200), .disk_index(3'd0), .prepare(prepare), .sd_lba(lba), .sd_rd(sd_rd),
	.sd_wr(sd_wr), .sd_ack(ack), .sd_buff_addr(baddr), .sd_buff_dout(bdout), .sd_buff_din(bdin), .sd_buff_wr(bwr),
	.input_active(1'b0), .input_addr(21'd0), .input_data(8'd0), .input_wr(1'b0), .buff_addr(), .buff_read(), .buff_din(8'd0));

integer bad = 0, moved = 0, i, k, p, writes = 0;
task fail(input [8*32-1:0] s); begin bad = bad + 1; if (bad < 8) $display("%0s at %0t: lba %0d", s, $time, lba); end endtask

// ---- the block number holds from the request to the end of its acknowledge
reg [31:0] held; reg up = 0;
always @(negedge clk) begin
	if ((sd_rd | sd_wr | ack) && up && lba !== held) begin moved = moved + 1; held = lba; end
	if ((sd_rd | sd_wr) && !up) held = lba;
	up = sd_rd | sd_wr | ack;
end

// ---- the host: 400 clocks late, then a byte every 4 clocks
reg   [7:0] disk [0:819199];
integer h, serve;
always begin
	@(posedge clk);
	if (sd_rd | sd_wr) begin
		repeat (400) @(posedge clk);
		serve = lba; ack <= 1;
		if (sd_wr) begin
			writes = writes + 1;
			for (h = 0; h < 512; h = h + 1) begin baddr <= h; repeat (4) @(posedge clk); disk[serve * 512 + h] = bdin; end
		end else begin
			repeat (8) @(posedge clk);
			for (h = 0; h < 512; h = h + 1) begin
				baddr <= h; bdout <= disk[serve * 512 + h]; bwr <= 1; @(posedge clk); bwr <= 0; repeat (3) @(posedge clk);
			end
		end
		repeat (8) @(posedge clk); ack <= 0; repeat (40) @(posedge clk);
	end
end

// ---- the Z80; track 5, side 0, 10 sectors of 512 bytes a side
reg [7:0] got;
task out(input [1:0] a, input [7:0] d); begin
	@(posedge clk); addr <= a; din <= d; io_en <= 1; wr <= 1; repeat (12) @(posedge clk); wr <= 0; io_en <= 0; repeat (12) @(posedge clk);
end endtask
task in(input [1:0] a); begin
	@(posedge clk); addr <= a; io_en <= 1; rd <= 1; repeat (12) @(posedge clk); got = dout; rd <= 0; io_en <= 0; repeat (12) @(posedge clk);
end endtask
task idle; begin i = 0; while (busy && i < 200000) begin @(posedge clk); i = i + 1; end if (busy) fail("busy for ever"); end endtask
task transfer(input [7:0] s, input w, input [7:0] key); begin
	out(2, s); out(0, w ? 8'hA0 : 8'h80);
	for (k = 0; k < 512; k = k + 1) begin
		i = 0; while (!drq && i < 200000) begin @(posedge clk); i = i + 1; end
		if (!drq) begin fail("no DRQ"); k = 512; end
		else if (w) out(3, k[7:0] ^ key);
		else begin in(3); if (got !== disk[(100 + s - 1) * 512 + k]) fail("wrong byte"); end
	end
	idle;
end endtask

initial begin
	for (i = 0; i < 819200; i = i + 1) disk[i] = (i >> 9) * 37 + i * 11 + (i >> 8);
	repeat (40) @(posedge clk); reset <= 0; repeat (40) @(posedge clk);
	mounted <= 1; repeat (20) @(posedge clk); mounted <= 0; repeat (20) @(posedge clk);
	i = 0; while (prepare && i < 4000000) begin @(posedge clk); i = i + 1; end
	if (prepare) fail("the scan does not end");
	out(0, 8'h00); idle; out(3, 8'd5); out(0, 8'h10); idle;       // RESTORE, SEEK track 5
	transfer(3, 0, 0);
	transfer(2, 1, 8'h5A);
	for (k = 0; k < 512; k = k + 1) if (disk[101 * 512 + k] !== (k[7:0] ^ 8'h5A)) fail("wrong byte written");
	// a Force Interrupt at every phase of a block, then at once a read of another sector
	for (p = 0; p < 2700; p = p + 37) begin
		out(2, 8'd4); out(0, 8'h80);
		wait (sd_rd); repeat (p) @(posedge clk);
		out(0, 8'hD8); out(0, 8'hD0);
		transfer(8'd6 + p[1:0], 0, 0);
	end
	if (bad == 0 && moved == 0 && writes == 1) $display("PASS sharpmz_fdc: %0d interrupted reads", (2700 + 36) / 37);
	else $display("FAIL sharpmz_fdc: %0d bad, the block number moved %0d times, %0d written", bad, moved, writes);
	$finish;
end
initial begin #400_000_000; $display("FAIL sharpmz_fdc: no end"); $finish; end
endmodule

module sharpmz_tape_tb;
parameter LAT = 35;
reg clk = 0; always #5 clk = ~clk;
reg         reset = 1, awe = 0, bwe = 0, brd = 0;
reg  [15:0] a = 0, b = 0;
reg   [7:0] ad = 0, bd = 0;
wire  [7:0] adout, bdout, be, bc;
wire        ardy, bbusy, drd, dwe;
wire [28:0] daddr; wire [63:0] ddin;
reg         dbusy = 0, dready = 0;
reg  [63:0] ddout;
tape_ddr dut(.clk(clk), .reset(reset), .a_addr(a), .a_we(awe), .a_din(ad), .a_dout(adout), .a_ready(ardy), .b_addr(b), .b_we(bwe), .b_rd(brd),
	.b_din(bd), .b_dout(bdout), .b_busy(bbusy), .DDRAM_CLK(), .DDRAM_BUSY(dbusy), .DDRAM_BURSTCNT(bc), .DDRAM_ADDR(daddr), .DDRAM_DOUT(ddout),
	.DDRAM_DOUT_READY(dready), .DDRAM_RD(drd), .DDRAM_DIN(ddin), .DDRAM_BE(be), .DDRAM_WE(dwe));

reg [7:0] ddr [0:65535], ref_ [0:65535];
integer i, i_wait, n, bad = 0, cold = 0, seq = 0, due = 0;
reg [15:0] a_last = 16'h8000;
reg [12:0] rl;
always @(posedge clk) begin                          // the DDR: commands in order, one read at a time
	dbusy <= ($random & 3) == 0; dready <= 0;
	if (dwe && !dbusy) for (i = 0; i < 8; i = i + 1) if (be[i]) ddr[{daddr[12:0], i[2:0]}] = ddin[i*8 +: 8];
	if (drd && !dbusy) begin rl = daddr[12:0]; due <= LAT; for (i = 0; i < 8; i = i + 1) ddout[i*8 +: 8] <= ddr[{rl, i[2:0]}]; end
	else if (due != 0) begin due <= due - 1; dready <= due == 1; end
	if ((drd | dwe) && (daddr[28:13] !== 16'h3000 || bc !== 8'd1)) bad = bad + 1;
end
always @(negedge clk) if (!reset) begin              // what is offered as ready must be the byte last written
	if (ardy && adout !== ref_[a]) bad = bad + 1;
	if (brd && !bbusy && bdout !== ref_[b]) bad = bad + 1;
end
task a_step(input [15:0] to, input w); begin
	@(posedge clk); a <= to; repeat (3) @(posedge clk);
	if (to == a_last + 16'd1) begin seq = seq + 1; if (!ardy) cold = cold + 1; end     // forward: the byte must be there already
	i_wait = 0; while (!ardy && i_wait < 4000) begin @(posedge clk); i_wait = i_wait + 1; end
	if (!ardy) bad = bad + 1;
	if (w) begin ad = $random; @(posedge clk); awe <= 1; @(posedge clk); awe <= 0; ref_[to] = ad; end
	a_last = to; repeat (LAT * 6 + 40) @(posedge clk);
end endtask
initial begin
	for (i = 0; i < 65536; i = i + 1) begin ddr[i] = i * 7 + (i >> 8); ref_[i] = i * 7 + (i >> 8); end
	repeat (20) @(posedge clk); reset <= 0; repeat (400) @(posedge clk);
	for (n = 0; n < 6000; n = n + 1) a_step(($random & 63) == 0 ? $random : a_last + 16'd1, ($random & 7) == 0);
	if (bad || cold > seq / 20) $display("FAIL sharpmz_tape: latency %0d, %0d wrong, %0d of %0d forward steps waited", LAT, bad, cold, seq);
	else $display("PASS sharpmz_tape: latency %0d, %0d of %0d forward steps waited", LAT, cold, seq);
	$finish;
end
initial begin                                        // port B: the host's download and the tape image's reads
	wait (!reset);
	forever begin
		repeat (($random & 255) + 6) @(posedge clk);
		b <= ($random & 3) ? b + 16'd1 : a + ($random & 15);
		if ($random & 1) begin
			@(posedge clk); if (b != a) begin bd = $random; bwe <= 1; @(posedge clk); bwe <= 0; ref_[b] = bd; end
			@(posedge clk); while (bbusy) @(posedge clk);
		end else begin
			@(posedge clk); brd <= 1; @(posedge clk); while (bbusy) @(posedge clk); brd <= 0; @(posedge clk);
		end
	end
end
endmodule
