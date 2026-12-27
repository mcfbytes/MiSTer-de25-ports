// SPDX-License-Identifier: GPL-3.0-or-later
// The DE10's sm510 (with its interface of tasks) and de25/rtl/sm510_flat.sv in lockstep on random programs, for cpu_id 0
// to 7: every output on every clock, among them the debug words (PC, Acc, B, carry, outputs, stage). gnw_sm510.sh runs it.
`timescale 1ns/1ps
module gnw_sm510_tb;
int unsigned n = 400000;
logic clk = 0;
always #5 clk = ~clk;

logic        clk_en = 0, reset = 1, acl = 0, sound = 0, wake = 0, ba = 0, beta = 0, acc_lcd = 0;
logic  [3:0] cpu = 0;
logic  [7:0] k = 0;
logic  [7:0] rom [4096];
logic  [7:0] mel [256];

`define OUTS(S) \
	wire [11:0] ra``S; wire rd``S; wire [7:0] ma``S; wire [1:0] h``S; wire [7:0] ss``S; \
	wire [15:0] sa``S, sb``S, sc``S, bs``S; wire [3:0] wp``S [16]; wire [3:0] wm``S [16]; wire [3:0] r``S; wire khz``S; \
	wire [63:0] de``S, dc``S, dm``S; logic [7:0] rq``S = 0, mq``S = 0; \
	always @(posedge clk) begin if (rd``S) rq``S <= rom[ra``S]; mq``S <= mel[ma``S]; end
`define PORTS(S) \
	.clk(clk), .clk_en(clk_en), .reset(reset), .acl(acl), .cpu_id(cpu), .default_sound_on(sound), .rom_data(rq``S), .rom_addr(ra``S), \
	.rom_rd_en(rd``S), .melody_data(mq``S), .melody_addr(ma``S), .input_k(k), .input_wake(wake), .input_ba(ba), .input_beta(beta), \
	.output_lcd_h_index(h``S), .output_shifter_s(ss``S), .segment_a(sa``S), .segment_b(sb``S), .segment_c(sc``S), .segment_bs(bs``S), \
	.w_prime(wp``S), .w_main(wm``S), .output_r(r``S), .accurate_lcd_timing(acc_lcd), .divider_1khz(khz``S), .debug_events(de``S), \
	.debug_cpu_state(dc``S), .debug_melody_state(dm``S)
`OUTS(_o)
`OUTS(_n)
sm510_de10 old(`PORTS(_o));
sm510      flat(`PORTS(_n));

logic w_same;
always_comb begin
	w_same = 1;
	for (int i = 0; i < 16; i++) if (wp_o[i] != wp_n[i] || wm_o[i] != wm_n[i]) w_same = 0;
end
int bad = 0, pcs = 0;

logic seen [4096], ops [256];
int nops = 0;
always @(negedge clk) if (!reset) begin
	if (!w_same || {ra_o, rd_o, ma_o, h_o, ss_o, sa_o, sb_o, sc_o, bs_o, r_o, khz_o, de_o, dc_o, dm_o} !=
			{ra_n, rd_n, ma_n, h_n, ss_n, sa_n, sb_n, sc_n, bs_n, r_n, khz_n, de_n, dc_n, dm_n}) begin
		bad++;
		if (bad < 5) $display("FAIL cpu %0d at %0t: pc %h %h, state %h %h, melody %h %h", cpu, $time, ra_o, ra_n, dc_o, dc_n, dm_o, dm_n);
	end
	if (!seen[ra_n]) begin seen[ra_n] = 1; pcs++; end
	if (rd_n && !ops[rom[ra_n]]) begin ops[rom[ra_n]] = 1; nops++; end
end

int fails = 0, one = -1;   // +cpu=N: that cpu_id only
// no CEND in every second program: a random one halts often
task program_(input int run);
	foreach (rom[i]) rom[i] = 8'($urandom);
	foreach (mel[i]) mel[i] = 8'($urandom);
	if (run[0]) foreach (rom[i]) if (rom[i] == 8'h5D || rom[i] == 8'h5E || rom[i] == 8'h74) rom[i] = 8'h0A;
endtask
initial begin
	void'($value$plusargs("n=%d", n));
	void'($value$plusargs("cpu=%d", one));
	for (int c = one < 0 ? 0 : one; c <= (one < 0 ? 7 : one); c++) for (int run = 0; run < 4; run++) begin
		cpu = c[3:0]; reset = 1; bad = 0; pcs = 0;
		foreach (seen[i]) seen[i] = 0;
		foreach (ops[i]) ops[i] = 0;
		nops = 0;
		program_(run);
		repeat (8) @(posedge clk);
		#1 reset = 0;
		for (int i = 0; i < n; i++) begin
			@(posedge clk); #1;
			clk_en = i % 3 == 0;
			// a random program soon loops or halts: new text under the running CPU, and at every fourth change a reset
			if (i % 4000 == 3999) program_(run);
			reset = i % 16000 > 15990;
			acl = $urandom % 20000 < 2 ? 1 : (acl && $urandom % 40 != 0);
			if ($urandom % 100 == 0) begin
				k = 8'($urandom); wake = $urandom % 2 == 0; ba = $urandom % 2 == 0; beta = $urandom % 2 == 0;
				acc_lcd = run[1]; sound = $urandom % 2 == 0;
			end
		end
		$display("cpu_id %0d program %0d: %0d clocks, %0d ROM addresses, %0d opcodes, %0d differences", c, run, n, pcs, nops, bad);
		if (bad != 0 || pcs < 400 || nops < 250) fails++;
	end
	if (fails == 0) $display("PASS"); else $display("FAIL: %0d programs", fails);
	$finish;
end
endmodule
