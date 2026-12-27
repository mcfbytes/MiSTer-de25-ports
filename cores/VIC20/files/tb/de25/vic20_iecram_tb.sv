// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/iecdrv_misc_a5.sv's RAMs in lockstep with rtl/iec_drive/iecdrv_misc.sv's (tb/de25/vic20_iecram.sh), one clock.
// Port B's address stays for two clocks after a write of a bit, and port A keeps off that byte: the drive does both.
`timescale 1ns/1ps
module vic20_iecram_tb;
reg clk = 0; always #5 clk = ~clk;
integer seed = 7, i, bad = 0, n = 0, moves = 0, hold = 0;

reg  [5:0] aa = 0, ab = 0; reg [7:0] da = 0, db = 0; reg wa = 0, wb = 0;
wire [7:0] qa0, qb0, qa1, qb1;
up_mem #(8, 6)     m0(.clock_a(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(qa0), .clock_b(clk), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(qb0));
iecdrv_mem #(8, 6) m1(.clock_a(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(qa1), .clock_b(clk), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(qb1));

reg  [5:0] ta = 0; reg [8:0] tb = 0; reg [7:0] td = 0; reg twa = 0, bd = 0, twb = 0;
wire [7:0] ra0, ra1; wire rb0, rb1;
up_bitmem #(6)     b0(.clock_a(clk), .address_a(ta), .data_a(td), .wren_a(twa), .q_a(ra0), .clock_b(clk), .address_b(tb), .data_b(bd), .wren_b(twb), .q_b(rb0));
iecdrv_bitmem #(6) b1(.clock_a(clk), .address_a(ta), .data_a(td), .wren_a(twa), .q_a(ra1), .clock_b(clk), .address_b(tb), .data_b(bd), .wren_b(twb), .q_b(rb1));

reg live = 0;
always @(negedge clk) if (live) begin
	n = n + 1;
	if ({qa0, qb0} !== {qa1, qb1}) begin bad = bad + 1; if (bad < 6) $display("mem at %0t: %h %h, upstream %h %h", $time, qa1, qb1, qa0, qb0); end
	if ({ra0, rb0} !== {ra1, rb1}) begin bad = bad + 1; if (bad < 6) $display("bitmem at %0t: %h %b, upstream %h %b", $time, ra1, rb1, ra0, rb0); end
end
always @(rb0) moves = moves + 1;
initial begin
	for (i = 0; i < 64; i = i + 1) begin @(posedge clk); #1 aa = i; da = i * 5; wa = 1; ta = i; td = i * 11; twa = 1; end
	@(posedge clk); #1 wa = 0; twa = 0; ab = 1; repeat (4) @(posedge clk);
	#1 live = 1;
	for (i = 0; i < 200000; i = i + 1) begin
		@(posedge clk); #1;
		// the data goes with the clock after the address here, as upstream leaves it out of its input register
		aa = $random(seed); ab = $random(seed); da = $random(seed); db = $random(seed); wa = $random(seed); wb = $random(seed);
		if (aa == ab) ab = ab + 1;
		if (hold > 0) begin hold = hold - 1; twb = 0; end
		else begin tb = $random(seed); bd = $random(seed); twb = ($random(seed) & 3) == 0; if (twb) hold = 2; end
		ta = $random(seed); td = $random(seed); twa = $random(seed);
		if (ta == tb[8:3]) ta = ta + 1;
	end
	if (bad == 0 && moves > 1000) $display("PASS %0d clocks in lockstep", n); else $display("FAIL %0d differences, %0d moves", bad, moves);
	$finish;
end
endmodule
