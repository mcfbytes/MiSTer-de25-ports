// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/ay_chip.sh's bench: two copies of the AY-3-8500, upstream's text (ay38500NTSC_ref) and this tree's. From
// COVER frames a game on, an output of `moves` that did not change is a failure too.
`timescale 1ns/1ps
module ay_chip_tb;
parameter FRAMES = 1200, FIRST = 0, LAST = 6, COVER = 600;
localparam LINE = 3072, FRAME = 262 * LINE;   // 48 MHz clocks: 64 us and 262 lines

reg clk = 0;
always #10 clk = ~clk;

// AY-3-8500.sv's ce_2m: one clock in 24
reg [5:0] div = 0;
reg       ce  = 0;
always @(posedge clk) begin
	div <= (div == 23) ? 6'd0 : div + 1'd1;
	ce  <= !div;
end

reg        reset = 0;
reg  [6:0] game  = 1;
reg        serve = 0, angle = 0, size = 0, speed = 0;
reg  [8:0] pos1 = 0, pos2 = 0, cap1 = 0, cap2 = 0;
wire       lp = (cap1 == 0), rp = game[4] ? (cap1 == 0) : (cap2 == 0);

// {RPout, LPout, BallOut, RPin_DWN, LPin_DWN, SyncOut, Rifle1_DWN, Tennis_DWN, SFout, syncH, syncV, Sound}
wire [11:0] a, b;
// what must move: ball, paddles, score field, syncs, sound. Practice has no left paddle (or202); the rifle games, which
// the menu does not offer, have no paddles (or205) and, with the rifle's inputs idle as in emu, no hit, score or sound
wire [11:0] moves = game[6:5] ? 12'b001000000110 : game[4] ? 12'b101000001111 : 12'b111000001111;
`define AY_PINS(o) \
	.superclock(clk), .clk(ce), .reset(reset), .pinRPout(o[11]), .pinLPout(o[10]), .pinBallOut(o[9]), \
	.pinRPin_DWN(o[8]), .pinLPin_DWN(o[7]), .pinSyncOut(o[6]), .pinRifle1_DWN(o[5]), .pinTennis_DWN(o[4]), \
	.pinSFout(o[3]), .syncH(o[2]), .syncV(o[1]), .pinSound(o[0]), .pinHitIn(o[0]), .pinShotIn(1'b1), \
	.pinManualServe(!serve), .pinBallAngle(!angle), .pinBatSize(!size), .pinBallSpeed(!speed), \
	.pinPractice(!game[4]), .pinSquash(!game[3]), .pinSoccer(!game[1]), .pinTennis(!game[0]), \
	.pinRifle1(!game[5]), .pinRifle2(!game[6]), .pinLPin(lp), .pinRPin(rp)
ay38500NTSC_ref r(`AY_PINS(a));
ay38500NTSC     d(`AY_PINS(b));

// the paddles: a line count after each vertical sync, as AY-3-8500.sv's player1cap and player2cap
wire hs = !a[2], vs = !a[1];
reg  hs1 = 0, vs1 = 0;
integer errs = 0, bad_frame = 0, stuck = 0, frames = 0, since = 0, i, g;
reg        start = 0;
reg [11:0] seen1 = 0, seen0 = 0;
reg  [3:0] top0 = 0, top1 = 0;             // the highest scores
always @(posedge clk) begin
	hs1 <= hs;
	vs1 <= vs;
	since <= since + 1;
	if (vs & !vs1) begin
		cap1 <= pos1;
		cap2 <= pos2;
		pos1 <= (pos1 + 9'd37) & 9'd255;
		pos2 <= (pos2 + 9'd53) & 9'd255;
		since <= 1;
		frames <= frames + 1;
		if (frames > 1 && since != FRAME) begin
			bad_frame <= bad_frame + 1;
			$display("game %0d: a frame of %0d clocks, not %0d", g, since, FRAME);
		end
	end
	else if (hs & !hs1) begin
		if (cap1 != 0) cap1 <= cap1 - 9'd1;
		if (cap2 != 0) cap2 <= cap2 - 9'd1;
	end
	seen1 <= seen1 | a;
	seen0 <= seen0 | ~a;
	if (r.ripple_ctr0[3:0] > top0) top0 <= r.ripple_ctr0[3:0];
	if (r.ripple_ctr1[3:0] > top1) top1 <= r.ripple_ctr1[3:0];
	if (start) begin
		frames <= 0;
		seen1 <= 0;
		seen0 <= 0;
		top0 <= 0;
		top1 <= 0;
	end
	if (a !== b) begin
		errs <= errs + 1;
		$display("%0t game %0d: upstream %b here %b", $time, g, a, b);
		if (errs == 9) begin
			$display("FAIL ay_chip: 10 differences, stopped");
			$finish;
		end
	end
end

initial begin
	for (g = FIRST; g <= LAST; g = g + 1) begin
		@(posedge clk);
		reset <= 0;
		start <= 1;
		game <= 7'd1 << g;
		{angle, size, speed} <= g[2:0];
		serve <= g[0];
		@(posedge clk);
		start <= 0;
		repeat (200) @(posedge clk);
		reset <= 1;
		for (i = 0; i < FRAMES; i = i + 1) begin
			repeat (FRAME) @(posedge clk);
			serve <= (i % 512) < 448;   // a manual serve after the first frame, and later some frames without
			if (i % 64 == 63) {angle, size, speed} <= {angle, size, speed} + 3'd3;
		end
		$display("game %0d: %0d vertical syncs, %0d differences so far", g, frames, errs);
		if (frames < FRAMES - 1) stuck = stuck + 1;
		$display("game %0d: outputs seen 1 %b, seen 0 %b, highest scores %0d and %0d", g, seen1, seen0, top0, top1);
		if (FRAMES >= COVER && (seen1 & seen0 & moves) !== moves) begin
			$display("game %0d: an output of the picture or the sound never moved", g);
			stuck = stuck + 1;
		end
	end
	if (FRAMES < COVER) $display("a short run: it does not check that the outputs moved");
	if (errs == 0 && bad_frame == 0 && stuck == 0) $display("PASS ay_chip: %0d clocks without a difference", 64'd1 * (LAST - FIRST + 1) * FRAMES * FRAME);
	else $display("FAIL ay_chip: %0d differences, %0d other faults", errs, bad_frame + stuck);
	$finish;
end
endmodule
