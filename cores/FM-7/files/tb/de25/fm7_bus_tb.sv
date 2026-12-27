// SPDX-License-Identifier: GPL-3.0-or-later
// The benches of tb/de25/fm7_bus.sh. fm7_fdc_tb: rtl/wd1793.sv with a host as slow as this board's link and commands cut short
// (from the SharpMZ port's bench). fm7_mux_tb: rtl/SDRAM_MUX.v and rtl/KANJI.v with a tape request at every phase of a kanji read.
`timescale 1ns/1ps

module fm7_fdc_tb;
reg clk = 0; always #5 clk = ~clk;
reg [1:0] cediv = 0; reg cpu = 0;                   // the command's own delay is 1023 of these ticks, 4092 clocks
wire        prepare;
wire        ce = cpu | prepare;                     // as FDC.v
always @(posedge clk) begin cediv <= cediv + 1'd1; cpu <= (cediv == 0); end

reg         reset = 1, io_en = 0, rd = 0, wr = 0, mounted = 0, ack = 0, bwr = 0;
reg   [1:0] addr = 0;
reg   [2:0] index = 0;
reg   [7:0] din = 0, bdout = 0;
reg   [8:0] baddr = 0;
wire  [7:0] dout, bdin;
wire [31:0] lba;
wire        sd_rd, sd_wr, drq, busy, intrq;
wd1793 #(.RWMODE(1), .EDSK(1)) dut(.clk_sys(clk), .ce(ce), .reset(reset), .io_en(io_en), .rd(rd), .wr(wr), .addr(addr), .din(din), .dout(dout),
	.drq(drq), .intrq(intrq), .busy(busy), .wp(1'b0), .fmt_wp(), .size_code(3'd4), .layout(1'b0), .side(1'b0), .ready(1'b1),
	.img_mounted(mounted), .img_size(20'd819200), .img_size_id(24'd819200), .disk_index(index), .prepare(prepare), .sd_lba(lba), .sd_rd(sd_rd),
	.sd_wr(sd_wr), .sd_ack(ack), .sd_buff_addr(baddr), .sd_buff_dout(bdout), .sd_buff_din(bdin), .sd_buff_wr(bwr),
	.input_active(1'b0), .input_addr(20'd0), .input_data(8'd0), .input_wr(1'b0), .buff_addr(), .buff_read(), .buff_din(8'd0));

integer bad = 0, moved = 0, cut = 0, i, k, p, n, writes = 0, last = -1;
task fail(input [8*32-1:0] s); begin bad = bad + 1; if (bad < 8) $display("%0s at %0t: lba %0d", s, $time, lba); end endtask

// ---- the block number holds from the request to the end of its acknowledge
reg [31:0] held; reg up = 0;
always @(negedge clk) begin
	if ((sd_rd | sd_wr | ack) && up && lba !== held) begin moved = moved + 1; held = lba; end
	if ((sd_rd | sd_wr) && !up) held = lba;
	up = sd_rd | sd_wr | ack;
end

// ---- the host: 4500 clocks late, then a byte every 4 clocks: 1.6 of the command's delays, as 1.4 ms and 1 ms on the board
localparam HOST = 7000;
reg   [7:0] disk [0:819199];
integer h, serve;
always begin
	@(posedge clk);
	if ((sd_rd | sd_wr) === 1'b1) begin
		serve = lba;                                    // Main reads the number first and sends the block later
		repeat (4500) @(posedge clk);
		last = serve; ack <= 1;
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

// ---- the CPU; track 5, side 0, 10 sectors of 512 bytes a side, so sector s is block 99 + s
reg [7:0] got;
task out(input [1:0] a, input [7:0] d); begin
	@(posedge clk); addr <= a; din <= d; io_en <= 1; wr <= 1; repeat (12) @(posedge clk); wr <= 0; io_en <= 0; repeat (12) @(posedge clk);
end endtask
task in(input [1:0] a); begin
	@(posedge clk); addr <= a; io_en <= 1; rd <= 1; repeat (12) @(posedge clk); got = dout; rd <= 0; io_en <= 0; repeat (12) @(posedge clk);
end endtask
task idle; begin i = 0; while (busy && i < 200000) begin @(posedge clk); i = i + 1; end if (busy) fail("busy for ever"); end endtask
task bytes(input [7:0] s, input w, input [7:0] key); begin
	for (k = 0; k < 512; k = k + 1) begin
		i = 0; while (!drq && i < 200000) begin @(posedge clk); i = i + 1; end
		if (!drq) begin fail("no DRQ"); k = 512; end
		else if (w) out(3, k[7:0] ^ key);
		else begin in(3); if (got !== disk[(99 + s) * 512 + k]) fail("wrong byte"); end
	end
end endtask
task transfer(input [7:0] s, input w, input [7:0] key); begin out(2, s); out(0, w ? 8'hA0 : 8'h80); bytes(s, w, key); idle; end endtask

initial begin
	for (i = 0; i < 819200; i = i + 1) disk[i] = (i >> 9) * 37 + i * 11 + (i >> 8);
	repeat (40) @(posedge clk); reset <= 0; repeat (40) @(posedge clk);
	mounted <= 1; repeat (20) @(posedge clk); mounted <= 0; repeat (20) @(posedge clk);
	i = 0; while (prepare && i < 4000000) begin @(posedge clk); i = i + 1; end
	if (prepare) fail("the scan does not end");
	out(0, 8'h00); idle; out(3, 8'd5); out(0, 8'h10); idle;       // RESTORE, SEEK track 5
	transfer(3, 0, 0);
	// a read cut at every phase of its block, then at once a read of another sector
	for (p = 0; p < HOST; p = p + 173) begin
		out(2, 8'd4); out(0, 8'h80);
		wait (sd_rd); repeat (p) @(posedge clk);
		out(0, 8'hD8); out(0, 8'hD0); cut = cut + 1;
		transfer(8'd6 + p[1:0], 0, 0);
	end
	// a write cut while its block goes out: that sector gets its bytes, no other is written, and the next read is right
	for (p = 0; p < HOST; p = p + 691) begin
		n = writes;
		out(2, 8'd2); out(0, 8'hA0); bytes(2, 1, p[7:0]);
		wait (sd_wr); repeat (p) @(posedge clk);
		out(0, 8'hD0); cut = cut + 1;
		transfer(8'd7, 0, 0);
		if (writes != n + 1) fail("not one block written");
		for (k = 0; k < 512; k = k + 1) if (disk[101 * 512 + k] !== (k[7:0] ^ p[7:0])) fail("wrong byte written");
	end
	// another disk of the container is chosen while a read is open: the scan starts at block 0, once, after the old block
	for (p = 0; p < HOST; p = p + 691) begin
		out(2, 8'd4); out(0, 8'h80);
		wait (sd_rd); repeat (p) @(posedge clk);
		index <= index ^ 3'd1; cut = cut + 1; repeat (4) @(posedge clk);
		i = 0; while (prepare && i < 4000000) begin @(posedge clk); i = i + 1; end
		if (prepare) fail("the second scan does not end");
		if (last != 0) fail("the scan did not read block 0");
		out(0, 8'hD0); idle;
		transfer(8'd9, 0, 0);
	end
	if (bad == 0 && moved == 0) $display("PASS fm7_fdc: %0d commands cut", cut);
	else $display("FAIL fm7_fdc: %0d bad, the block number moved %0d times", bad, moved);
	$finish;
end
initial begin #2_000_000_000; $display("FAIL fm7_fdc: no end"); $finish; end
endmodule

module fm7_mux_tb;
reg clk = 0; always #5 clk = ~clk;
reg         rst_n = 0, w20 = 1, w21 = 1, r22 = 1, r23 = 1, tape_rd = 0, dl = 0;
reg   [7:0] d = 0, dd = 0;
reg  [24:0] ta = 0, da = 0;
wire  [7:0] kq;
wire [16:0] ka;
wire        krd, kgnt, krdy, we, rd;
wire [24:0] a;
wire  [7:0] din;
reg         ready = 1;
reg  [15:0] q = 0;
KANJI kan(.CLKSYS(clk), .RESETBn(rst_n), .MDATABUS_in(d), .WFD20n(w20), .WFD21n(w21), .RFD22n(r22), .RFD23n(r23), .MDATABUS_out(kq),
	.KANJI_ADDR(ka), .KANJI_RD(krd), .KANJI_GNT(kgnt), .KANJI_READY(krdy), .KANJI_DATA(q));
SDRAM_MUX dut(.CLKSYS(clk), .DL_WR(dl), .DL_ADDR(da), .DL_DATA(dd), .TAPE_ADDR(ta), .TAPE_RD(tape_rd), .TAPE_READY(),
	.KANJI_ADDR(25'h0400000 + {8'd0, ka}), .KANJI_RD(krd), .KANJI_GNT(kgnt), .KANJI_READY(krdy), .ROMSET_ADDR(25'd0), .ROMSET_RD(1'b0),
	.ROMSET_GNT(), .ROMSET_READY(), .SD_ADDR(a), .SD_DIN(din), .SD_WE(we), .SD_RD(rd), .SD_READY(ready), .SD_DOUT(q), .SD_DOUT_OUT());

// ---- v2.1's user side: a request is an edge; the row leaves from the address of the ACTIVE's clock, the column 2 clocks later
function [15:0] word(input [24:0] x); word = (x[24:1] * 24'h9E3779) >> 5; endfunction
reg         old_rd = 0, old_we = 0, nrd = 0, nwe = 0, isw = 0;
reg  [24:0] s = 0, wa = 0;
reg  [12:0] row = 0;
reg   [4:0] st = 0, refresh = 0;
always @(posedge clk) begin
	case (st)
		0: if (refresh != 0) refresh <= refresh - 1'd1;
			else if (nrd | nwe) begin nrd <= 0; nwe <= 0; isw <= nwe; row <= s[13:1]; st <= 1; end
		1: st <= 2;
		2: begin if (isw) begin wa <= {s[24:14], row, s[0]}; ready <= 1; st <= 8; end else begin q <= word({s[24:14], row, 1'b0}); st <= 3; end end
		5: begin ready <= 1; st <= 6; end
		10: begin st <= 0; refresh <= ($random & 3) == 0 ? 5'd8 : 5'd0; end
		default: st <= st + 1'd1;
	endcase
	old_rd <= rd; old_we <= we;
	if (we & ~old_we) begin s <= a; ready <= 0; nwe <= 1; end
	if (rd & ~old_rd) begin s <= a; if (!(ready & ~isw & s[24:1] == a[24:1])) begin ready <= 0; nrd <= 1; end end
end

integer bad_t = 0, bad_k = 0, bad_w = 0, n = 0, p, m;
reg [15:0] kad, kw, tw;
initial begin
	repeat (20) @(posedge clk); rst_n <= 1; repeat (20) @(posedge clk);
	for (m = 0; m < 6; m = m + 1) for (p = 0; p < 48; p = p + 1) begin
		n = n + 1;
		if (m != 5) kad = $random;                      // m = 5: the same word again, which the controller does not fetch
		ta = {4'd0, $random} & 25'h01FFFFE; da = $random; dd = $random;
		fork
			begin                                       // STD <$20: two writes 8 clocks apart, as in the tape turbo
				repeat (16) @(posedge clk);
				if (m != 4) begin d <= kad[15:8]; w20 <= 0; repeat (3) @(posedge clk); w20 <= 1; repeat (5) @(posedge clk); end
				d <= kad[7:0];  w21 <= 0; repeat (3) @(posedge clk); w21 <= 1;
			end
			if (m != 4) begin                           // the tape decoder: up at a falling edge, the word taken one tick later
				repeat (p) @(posedge clk); @(negedge clk); tape_rd = 1;
				repeat (144) @(negedge clk);
				if (!ready || q !== word(ta)) bad_t = bad_t + 1;
				tape_rd = 0;
			end else begin                              // or a byte of a download: its address must not be lost
				repeat (p) @(posedge clk); dl <= 1; @(posedge clk); dl <= 0;
				repeat (60) @(posedge clk); if (wa !== da) bad_w = bad_w + 1;
			end
		join
		repeat (60) @(posedge clk);
		r22 = 0; #1 kw[7:0] = kq; r22 = 1; r23 = 0; #1 kw[15:8] = kq; r23 = 1;
		tw = word({8'h20, kad, 1'b0});
		if (m != 4 && kw !== tw) bad_k = bad_k + 1;
	end
	if (bad_t == 0 && bad_k == 0 && bad_w == 0) $display("PASS fm7_mux: %0d meetings", n);
	else $display("FAIL fm7_mux: of %0d meetings wrong: tape %0d, kanji %0d, download %0d", n, bad_t, bad_k, bad_w);
	$finish;
end
endmodule
