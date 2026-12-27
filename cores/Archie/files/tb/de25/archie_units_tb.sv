// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/archie_units.sh: the DE25-Nano's page table lookup, RAMs and video clock, each against what it stands for:
// upstream's memc_translator.v; models of upstream's altsyncram and VHDL RAMs; and a clock that changes without a glitch.
`timescale 1ns/1ps

module archie_translator_tb;
parameter integer SEED = 1, N = 40000;
reg clk = 0; always #5 clk = ~clk;
reg wr = 0, spvmd = 0, osmd = 0, mw = 0; reg [1:0] ps = 3; reg [25:0] ai = 0;
wire [25:0] a0, a1; wire v0, v1;
memc_translator_up up(.clkcpu(clk), .wr(wr), .page_size(ps), .spvmd(spvmd), .osmd(osmd), .mem_write(mw), .addr_i(ai), .addr_o(a0), .valid(v0));
memc_translator    dn(.clkcpu(clk), .wr(wr), .page_size(ps), .spvmd(spvmd), .osmd(osmd), .mem_write(mw), .addr_i(ai), .addr_o(a1), .valid(v1));
integer i, bad = 0, hits = 0, misses = 0, seed = SEED;
initial begin
	for (i = 0; i < N && bad < 5; i = i + 1) begin
		@(negedge clk);
		wr = $unsigned($random(seed)) % 8 == 0;
		if (i % 500 == 0) ps = $random(seed);
		{spvmd, osmd, mw} = $random(seed);
		ai = $random(seed);
		if (!wr) ai[25:20] = 0;                // 32 logical pages of 32 KB: hits, misses and several hits at once
		else ai[22:17] = 0;                    // the logical page a write programs is addr_i[22:12]
		#4;                                    // before the next rising edge: the lookup is combinational
		if (a0 !== a1 || v0 !== v1) begin bad = bad + 1; $display("BENCH %h: %h %b, wanted %h %b", ai, a1, v1, a0, v0); end
		if (v0) hits = hits + 1; else misses = misses + 1;
	end
	if (bad == 0 && hits > N / 20 && misses > N / 20) $display("PASS translator: %0d hits, %0d misses", hits, misses);
	else $display("FAIL translator: %0d bad, %0d hits, %0d misses", bad, hits, misses);
	$finish;
end
endmodule

module archie_ram_tb;
parameter integer SEED = 1, N = 200000;
reg clk = 0; always #5 clk = ~clk;
integer seed = SEED, bad = 0, i, k;
task fail(input integer what); begin bad = bad + 1; if (bad < 8) $display("BENCH RAM %0d differs at %0t", what, $time); end endtask

// ide.v's buffers: two ports, new data on an own write; a word one port writes is not compared on the other
reg  [11:0] aa = 0, ab = 0; reg [15:0] da = 0, db = 0; reg wa = 0, wb = 0; wire [15:0] qa, qb;
dpram #(12, 16) ide(.clock(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(qa), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(qb));
reg [15:0] m0 [0:4095]; reg [15:0] ea, eb; reg ca = 0, cb = 0;
// the CMOS RAM: 256 bytes and 128 words of one memory, with its contents
reg   [7:0] ba = 0, bd = 0; reg bw = 0; wire [7:0] bq; reg [6:0] wad = 0; reg [15:0] wd = 0; reg ww = 0; wire [15:0] wq;
archie_cmos_a5 cram(.clock(clk), .address_a(ba), .data_a(bd), .wren_a(bw), .q_a(bq), .address_b(wad), .data_b(wd), .wren_b(ww), .q_b(wq));
reg   [7:0] m1 [0:255]; reg [7:0] eba; reg [15:0] ewb; reg c1 = 0, c2 = 0;
// the cache's RAMs: registered output, two clocks
reg   [7:0] la = 0; reg [20:0] ld = 0; reg lw = 0; wire [20:0] lq; reg [20:0] m2 [0:255], l1, l2;
sram_line_en #(.DATA_WIDTH(21), .ADDRESS_WIDTH(8), .INITIALIZE_TO_ZERO(1)) tag(.i_clk(clk), .i_address(la), .i_write_data(ld), .i_write_enable(lw), .o_read_data(lq));
reg [127:0] sd = 0; reg [15:0] be = 0; wire [127:0] sq; reg [127:0] m3 [0:255], s1, s2, t; reg sk1 = 0, sk2 = 0;
sram_byte_en #(.DATA_WIDTH(128), .ADDRESS_WIDTH(8)) dat(.i_clk(clk), .i_write_data(sd), .i_write_enable(lw), .i_address(la), .i_byte_enable(be), .o_read_data(sq));

initial begin
	$readmemh("cmos.hex", m1);
	for (i = 0; i < 4096; i = i + 1) begin m0[i] = 0; ide.ram.mem[i] = 0; end    // the device clears them at configuration
	for (i = 0; i < 256; i = i + 1) begin m2[i] = 0; m3[i] = 0; tag.line[i] = 0; end
end
genvar g;
generate for (g = 0; g < 16; g = g + 1) begin : z integer j; initial for (j = 0; j < 256; j = j + 1) dat.lane[g].ram.line[j] = 0; end endgenerate

initial begin
	for (i = 0; i < N; i = i + 1) begin
		@(negedge clk);
		aa = $unsigned($random(seed)) % 64; ab = $unsigned($random(seed)) % 64; da = $random(seed); db = $random(seed); {wa, wb} = $random(seed);
		if (wa && wb && aa == ab) wb = 0;
		// the first 600 clocks read every byte and word of the contents; then writes too
		if (i < 600) begin ba = i; wad = i; bw = 0; ww = 0; end
		else begin ba = $random(seed); wad = $random(seed); {bw, ww} = $random(seed); if (ba[7:1] == wad) ww = ww & ~bw; end
		bd = $random(seed); wd = $random(seed);
		la = $unsigned($random(seed)) % 40; ld = $random(seed); sd = {$random(seed), $random(seed), $random(seed), $random(seed)}; lw = $random(seed);
		be = ($random(seed) & 1) ? 16'hFFFF : $random(seed);
		#1;                                    // the outputs of the last edge, under the next addresses
		if (ca && qa !== ea) fail(0);
		if (cb && qb !== eb) fail(1);
		if (c1 && bq !== eba) fail(2);
		if (c2 && wq !== ewb) fail(3);
		if (i > 3 && lq !== l2) fail(4);
		if (i > 3 && sk2 && sq !== s2) fail(5);
		// what the next rising edge does
		ca = !(wb && aa == ab); cb = !(wa && aa == ab);
		ea = wa ? da : m0[aa]; eb = wb ? db : m0[ab];
		if (wa) m0[aa] = da; if (wb) m0[ab] = db;
		c1 = !(ww && ba[7:1] == wad); c2 = !(bw && ba[7:1] == wad);
		eba = bw ? bd : m1[ba]; ewb = ww ? wd : {m1[{wad, 1'b1}], m1[{wad, 1'b0}]};
		if (bw) m1[ba] = bd; if (ww) {m1[{wad, 1'b1}], m1[{wad, 1'b0}]} = wd;
		l2 = l1; l1 = lw ? ld : m2[la]; if (lw) m2[la] = ld;
		t = m3[la]; for (k = 0; k < 16; k = k + 1) if (lw && be[k]) t[k*8 +: 8] = sd[k*8 +: 8];
		s2 = s1; sk2 = sk1; s1 = t; sk1 = !lw || &be;      // a disabled byte's output on a write is not used by the core
		m3[la] = t;
	end
	if (bad == 0) $display("PASS rams: %0d clocks", N); else $display("FAIL rams: %0d differences", bad);
	$finish;
end
endmodule

// ---- the video clock
module pll_model #(parameter real HALF = 5.0) (input refclk, rst, output reg outclk, output reg locked);
initial begin outclk = 0; locked = 0; wait (rst === 0); #300 locked = 1; forever #(HALF) outclk = ~outclk; end
endmodule
module de25_pll_vid(input refclk, rst, output outclk_0, outclk_1, locked);
wire l2;
pll_model #(5.208333) a(refclk, rst, outclk_0, locked); pll_model #(10.416667) b(refclk, rst, outclk_1, l2);
endmodule
module de25_pll_vid_alt(input refclk, rst, output outclk_0, locked); pll_model #(9.930315) a(refclk, rst, outclk_0, locked); endmodule
module de25_pll_vid_alt2(input refclk, rst, output outclk_0, locked); pll_model #(6.944444) a(refclk, rst, outclk_0, locked); endmodule
// a glitch-free selector: each branch closes on its own falling edge, and opens there when the others are closed
module de25_clkmux4(input inclk0x, inclk1x, inclk2x, inclk3x, input [1:0] clkselect, input ena, output outclk);
wire [3:0] c = {inclk3x, inclk2x, inclk1x, inclk0x};
reg  [3:0] on = 0, on1 = 0;
genvar g;
generate for (g = 0; g < 4; g = g + 1) begin : br
	always @(negedge c[g]) begin on1[g] <= ena && clkselect == g && (on & ~(4'd1 << g)) == 0; on[g] <= on1[g] && ena && clkselect == g && (on & ~(4'd1 << g)) == 0; end
end endgenerate
assign outclk = |(c & on);
endmodule

module archie_vclk_tb;
reg fab = 0, sys = 0; always #10 fab = ~fab; always #11.904762 sys = ~sys;
reg rst = 1, reset = 1; reg [1:0] want = 0;
wire out, locked, busy;
video_clk dut(.refclk(fab), .rst(rst), .clk_fab(fab), .clk(sys), .reset(reset), .desired(want), .outclk(out), .locked(locked), .busy(busy));
integer bad = 0, n, b, t, edges = 0; realtime rise = 0, fell = 0, p0;
real per [0:3];
always @(posedge out) begin edges = edges + 1; if (rise > 0 && $realtime - fell < 5.1) bad = bad + 1; rise = $realtime; end
always @(negedge out) begin if ($realtime - rise < 5.1) bad = bad + 1; fell = $realtime; end
task settle(input integer lo, input integer hi); begin
	n = 0; while (busy && n < 9000) begin @(posedge sys) #1 n = n + 1; end
	if (n < lo || n > hi) begin bad = bad + 1; $display("BENCH busy for %0d clocks", n); end
end endtask
initial begin
	per[0] = 20.833333; per[1] = 19.860630; per[2] = 13.888889; per[3] = 10.416667;
	#200 rst = 0; #1000 @(posedge sys) #1 reset = 0;
	settle(8190, 8194);                    // in reset the 96 MHz clock is selected, as on the DE10
	@(posedge sys) #1; if (!busy || !locked) begin bad = bad + 1; $display("BENCH profile 0 is not taken"); end
	settle(8190, 8194);
	for (t = 0; t < 16; t = t + 1) begin   // every change of profile
		want = t[1:0] ^ t[3:2];
		repeat (3) @(posedge sys);
		#1 settle(0, 8194);
		repeat (4) @(posedge out); p0 = $realtime; repeat (100) @(posedge out);
		if (($realtime - p0) / 100 < per[want] * 0.9995 || ($realtime - p0) / 100 > per[want] * 1.0005) begin bad = bad + 1; $display("BENCH profile %0d: period %f", want, ($realtime - p0) / 100); end
	end
	if (bad == 0 && edges > 10000) $display("PASS video_clk: %0d edges", edges); else $display("FAIL video_clk: %0d faults, %0d edges", bad, edges);
	$finish;
end
initial #20000000 begin $display("FAIL video_clk did not finish"); $finish; end
endmodule
