// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/cdi_sector.sh: rtl/hps_cd_sector_cache.sv behind the mailbox's request records (sys/ocram_blk_req.sv) and a
// host that answers a record once, late, and only if the request still stands with that LBA. Seeks come at any time, a
// third of them under a standing request. PASS: every sector the CDIC gets is the next one after the last seek, and
// each seek delivers.
`timescale 1ns/1ps
module cdi_sector_tb;
parameter SEEKS = 40;
localparam WORDS = 1284;
reg clk = 0;
always #17 clk = ~clk;

reg         reset = 1, ack = 0, wr = 0, seek = 0, tick = 0, stop = 0;
reg  [31:0] seek_lba = 0;
reg  [15:0] din = 0;
wire        req, dv, done;
wire [31:0] lba;
wire [15:0] dout;
hps_cd_sector_cache dut (.clk(clk), .reset(reset), .cd_hps_lba(lba), .cd_hps_req(req), .cd_hps_ack(ack),
	.cd_hps_data_valid(wr), .cd_hps_data(din), .seek_lba(seek_lba), .seek_lba_valid(seek), .cd_data(dout),
	.cd_data_valid(dv), .sector_tick(tick), .sector_delivered(done), .stop_sector_delivery(stop),
	.config_disable_seek_time(1'b1));

wire        go;
wire [32:0] rec;
ocram_blk_req #(.SEC_EN(1)) rq (.clk_sys(clk), .x_en(1'b1), .x_req(req), .x_lba(lba), .x_ack(ack), .x_hps_ack(1'b0),
	.xm_en(2'd0), .xm_rd(2'd0), .xm_wr(2'd0), .xm_lba(64'd0), .xm_cnt(12'd0), .xm_ack(2'd0), .xm_hps_ack(2'd0),
	.rc_go(go), .rc_d(rec), .rc_busy(1'b0), .mrc_go(), .mrc_d(), .mrc_busy(1'b0), .rest());

function [15:0] word(input [31:0] l, input integer i);
	word = (l[15:0] * 16'd2053) ^ i[15:0];
endfunction

// the host
reg        have = 0;
reg [31:0] rl = 0;
integer    i, skipped = 0, served = 0, got = 0, s;
always @(posedge clk) if (go) begin have <= rec[32]; rl <= rec[31:0]; end
initial forever begin
	@(negedge clk);
	if (have) begin
		repeat (20 + $unsigned($random) % 3000) @(negedge clk);
		// now and then a busy host: else no request stands beyond the CDIC's reading of a sector, which a seek waits for
		if (s % 3 == 1 && got >= 3) repeat (12000) @(negedge clk);
		if (have && req && lba == rl) begin
			ack = 1; have = 0; served = served + 1;
			repeat (3) @(negedge clk);
			for (i = 0; i < WORDS; i = i + 1) begin
				wr = 1; din = word(rl, i); @(negedge clk); wr = 0; @(negedge clk);
			end
			repeat (3) @(negedge clk);
			ack = 0;
		end else begin have = 0; skipped = skipped + 1; end
	end
end

// The sector clock: cdi_sector.sh shortens the cache's 256-clock word pace to 8, and refills must still fit beside it
initial forever begin repeat (40000) @(negedge clk); tick = 1; @(negedge clk); tick = 0; end

// the CDIC. Words of the sector being read when a seek comes still arrive, as on the DE10: judged from the next sector.
integer    n = 0, errs = 0, since = 0, under = 0;
reg [31:0] exp = 0;                 // the sector expected
reg        sync = 0;                 // this sector is judged
reg        fresh = 0;                // the first sector after a seek is still to come
always @(posedge clk) begin
	if (tick) begin n <= 0; sync <= fresh || got > 0; end
	if (dv) n <= n + 1;
end
// the word stands in the clock of its cd_data_valid
always @(posedge clk) if (dv && sync && dout !== word(exp, n)) begin
	errs = errs + 1;
	if (errs < 10) $display("FAIL word %0d of sector %0d at %0t: %h, wanted %h", n, exp, $time, dout, word(exp, n));
end
always @(negedge clk) if (done && sync) begin exp = exp + 1; got = got + 1; fresh = 0; end

initial begin
	repeat (SEEKS * 1000000) @(negedge clk);
	$display("FAIL cdi_sector: no end, seek %0d", s); $finish;
end

initial begin
	repeat (20) @(negedge clk); reset = 0;
	repeat (100) @(negedge clk);
	for (s = 0; s < SEEKS; s = s + 1) begin
		if (s % 3 == 1) while (!(req && !ack)) @(negedge clk);          // under a request the host has not answered
		else repeat ($unsigned($random) % 9000) @(negedge clk);
		while (dut.providing_data || (s % 3 == 1 && !(req && !ack))) @(negedge clk);
		if (req && !ack) under = under + 1;
		seek_lba = 32'd1000 * (s + 1) + $unsigned($random) % 500; seek = 1; @(negedge clk); seek = 0;
		exp = seek_lba; got = 0; fresh = 1; since = 0;
		while (got < 3 && since < 25 * 40000) begin @(negedge clk); since = since + 1; end
		if (got < 3) begin errs = errs + 1; $display("FAIL seek %0d to %0d delivers nothing: request %b, record %b", s, seek_lba, req, have); s = SEEKS; end
	end
	if (errs == 0 && under >= SEEKS / 3) $display("PASS cdi_sector: %0d seeks, %0d of them under a request, %0d sectors served, %0d answers skipped", SEEKS, under, served, skipped);
	else $display("FAIL cdi_sector: %0d errors, %0d seeks under a request", errs, under);
	$finish;
end
endmodule
