// SPDX-License-Identifier: GPL-3.0-or-later
// c128.sv's tape section around the core's own c1530 (GHDL's netlist), twice: `tap_new` is the DE25 text, `tap_ref` the same
// with the DE10's combinational tap_reset (c128_tape.sh cuts both). Same tapes, motor and memory: the same pulses, three clocks unlike at most.
`timescale 1ns/1ps
module c128_tape_tb;
parameter integer SEED = 1;
reg clk = 0; always #15.859 clk = ~clk;
reg reset_n = 0, dl = 0, motor = 1, stall = 0; reg [24:0] la = 0; reg [1:0] ver = 0; reg [31:0] st = 32'h0;
reg [4:0] cyc = 0; always @(posedge clk) cyc <= cyc + 1'd1;
wire io_cycle = cyc < 16;                                  // one slot in 32 clocks, as the machine gives them
reg [7:0] mem [0:4095]; integer i, k, s = SEED, bad = 0, edges = 0, redges = 0, late = 0, plays = 0, unloads = 0, errs = 0;
wire [3:0] nq, rq; wire [24:0] na, ra;
tap_new n(clk, reset_n, dl, la, ver, st, io_cycle & ~stall, motor, mem[na[11:0]], na, nq);
tap_ref r(clk, reset_n, dl, la, ver, st, io_cycle & ~stall, motor, mem[ra[11:0]], ra, rq);
reg [3:0] nd = 0, rd = 0; reg go = 0; integer run = 0;
always @(posedge clk) begin
	#1;
	// at the player's error the DE10's clear removes its own cause at once; the DE25's starts a clock later and lasts a clock:
	// three clocks in all, and then the same again
	run = go && nq !== rq ? run + 1 : 0;
	if (run != 0) late = late + 1;
	if (run > 3) begin bad = bad + 1; if (bad < 6) $display("BENCH read/sense/run/loaded %b, wanted %b for %0d clocks at %0t", nq, rq, run, $time); end
	if (go) begin
		if (^nq === 1'bx) begin bad = bad + 1; if (bad < 6) $display("BENCH x on an output: %b at %0t", nq, $time); end
		if (nq[3] != nd[3]) edges = edges + 1;
		if (rq[3] != rd[3]) redges = redges + 1;
		if (!nq[2] && nd[2]) plays = plays + 1;
		if (!nq[0] && nd[0]) unloads = unloads + 1;
		if (n.cass_finish) errs = errs + 1;
	end
	nd = nq; rd = rq;
end
task load(input integer len, input [1:0] v); begin
	for (i = 0; i < 4096; i = i + 1) mem[i] = 0;
	for (i = 20; i < len; i = i + 1)
		if ($unsigned($random(s)) % 16 != 0) mem[i] = 1 + $unsigned($random(s)) % 9;
		else if (v != 0) begin mem[i + 1] = $random(s); mem[i + 2] = 1; i = i + 3; end     // 0 and a 24-bit length
	ver = v;
	@(negedge clk) dl = 1;
	for (i = 0; i < len; i = i + 1) begin la = i; repeat (4) @(negedge clk); end
	dl = 0; repeat (300) @(negedge clk);
end endtask
task ms(input real m); repeat (m * 31528) @(negedge clk); endtask
initial begin
	#2000 reset_n = 1; repeat (50) @(negedge clk); go = 1;
	motor = 0;
	for (k = 0; k < 3; k = k + 1) begin                      // versions 0 to 2: started by the download, played to the end
		load(400, k); ms(12); motor = 1; ms(13 + k); motor = 0; ms(30);
		motor = 1; ms(12);                                      // the motor stops at the end: unloaded
		motor = 0; ms(11);
	end
	load(300, 1); ms(12); stall = 1; ms(40); stall = 0; ms(30);    // the memory gives nothing: the player's error
	motor = 1; ms(12); motor = 0; ms(11);
	load(60, 1); ms(20);                                    // shorter than the unload mark: never played, on both
	if (bad == 0 && edges > 1000 && edges == redges && plays == 4 && unloads >= 4 && errs > 0 && na == ra)
		$display("PASS: %0d edges, %0d plays, %0d unloads, %0d clocks of the player's error, %0d clocks unlike the DE10", edges, plays, unloads, errs, late);
	else $display("FAIL: bad %0d edges %0d/%0d plays %0d unloads %0d errors %0d play address %0d/%0d", bad, edges, redges, plays, unloads, errs, na, ra);
	$finish;
end
endmodule
