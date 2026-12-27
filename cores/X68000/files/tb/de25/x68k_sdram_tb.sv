// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/x68k_sdram.sh: de25/rtl/SDRAMC_a5.vhd (as GHDL's netlist) on a strict model of the board's chip,
// IS42VM16320G-6, with full-page bursts. Block reads with their wrap, burst writes with byte masks and refreshes at
// random; every word is compared with a plain memory and no figure of the data sheet may be missed.
`timescale 1ps/1ps
module x68k_sdram_chip #(
	parameter TCK = 12500, TAC = 8000, TOH = 2500, XRET = 5000, DIN = 1000,
	parameter TRCD = 18000, TRP = 18000, TRC = 60000, TRAS = 42000, TWR = 15000, TRFC = 80000, TIS = 1500, TIH = 1000
) (
	input wire clk, input wire [12:0] a, input wire [1:0] ba, input wire ncs, nras, ncas, nwe, dqml, dqmh, inout wire [15:0] dq
);
localparam WORDS = 1 << 18;            // 4 banks x 64 rows x 1024 columns: a higher row shares one of them
reg [15:0] mem [0:WORDS-1];
integer viol = 0, n_ref = 0, n_mrs = 0, n_pall = 0, init_ref = 0, i;
reg  [3:0] open = 0;
reg [12:0] row [0:3];
time       t_act [0:3], t_pre [0:3], t_wr [0:3], t_ref = 0, t_edge = 0, t_chg = 0;
initial for (i = 0; i < 4; i = i + 1) begin t_act[i] = 0; t_pre[i] = 0; t_wr[i] = 0; row[i] = 0; end
wire [20:0] #(DIN) pin = {a, ba, ncs, nras, ncas, nwe, dqml, dqmh};
wire [15:0] #(DIN) dq_i = dq;
wire [12:0] pa = pin[20:8];
wire  [1:0] pb = pin[7:6];

task bad(input [8*24-1:0] what); begin viol = viol + 1; if (viol < 12) $display("%0t: chip, %0s", $time, what); end endtask
always @(pin) begin t_chg = $time; if (t_edge > 0 && $time - t_edge < TIH) bad("hold"); end

// a burst runs from its column until BURST STOP, PRECHARGE or another command to the array
reg        rd_on = 0, wr_on = 0;
reg  [1:0] bb = 0;
reg  [9:0] col = 0;
reg [15:0] p1 = 0;                     // CL2: read at one edge, driven after the next
reg        v1 = 0;
reg  [1:0] m1 = 0;                     // DQM acts on reads two edges later
reg [15:0] dq_o = 0;
reg        dq_e = 0;
assign dq = dq_e ? dq_o : 16'bz;
function [17:0] at(input [1:0] b, input [9:0] c); at = {b, row[b][5:0], c}; endfunction

always @(posedge clk) begin
	t_edge = $time;
	if (t_chg > 0 && $time - t_chg < TIS) bad("setup");
	if (!pin[5]) case (pin[4:2])
		3'b011: begin
			if (open[pb]) bad("ACTIVE, open bank");
			if (t_act[pb] > 0 && $time - t_act[pb] < TRC) bad("tRC");
			if ($time - t_pre[pb] < TRP) bad("tRP");
			if (t_ref > 0 && $time - t_ref < TRFC) bad("tRFC");
			open[pb] = 1; row[pb] = pa; t_act[pb] = $time;
		end
		3'b101, 3'b100: begin
			if (!open[pb]) bad("READ or WRITE, closed bank");
			if ($time - t_act[pb] < TRCD) bad("tRCD");
			if (pa[10]) bad("auto precharge");
			rd_on = pin[2]; wr_on = !pin[2]; bb = pb; col = pa[9:0];
			if (wr_on && dq_e) bad("WRITE, chip drives DQ");
		end
		3'b110: begin rd_on = 0; wr_on = 0; end
		3'b010: begin
			if (pa[10]) n_pall = n_pall + 1;
			for (i = 0; i < 4; i = i + 1) if ((pa[10] || i == pb) && open[i]) begin
				if ($time - t_act[i] < TRAS) bad("tRAS");
				if (t_wr[i] > 0 && $time - t_wr[i] < TWR) bad("tWR");
				open[i] = 0; t_pre[i] = $time;
			end
			if (pa[10] || pb == bb) begin rd_on = 0; wr_on = 0; end
		end
		3'b001: begin
			if (|open) bad("REFRESH, open bank");
			for (i = 0; i < 4; i = i + 1) if ($time - t_pre[i] < TRP) bad("tRP before REFRESH");
			if (t_ref > 0 && $time - t_ref < TRFC) bad("tRFC");
			t_ref = $time; n_ref = n_ref + 1; if (n_mrs == 0) init_ref = init_ref + 1;
		end
		3'b000: begin
			if (|open || $time - t_ref < TRFC) bad("LOAD MODE");
			if (pa !== 13'h027) bad("mode is not CL2, full page");
			n_mrs = n_mrs + 1;
		end
		default: ;
	endcase
	if (wr_on) begin
		if (!pin[1]) mem[at(bb, col)][7:0]  = dq_i[7:0];
		if (!pin[0]) mem[at(bb, col)][15:8] = dq_i[15:8];
		t_wr[bb] = $time; col = col + 1;
	end
	// the word read at the last edge goes out now
	// m1 is the DQM of the edge before this one, two before the edge that takes the word
	dq_e <= #(TOH + XRET) v1 && !(&m1);
	dq_o <= #(TOH + XRET) 16'hxxxx;
	if (v1) dq_o <= #(TAC + XRET) {m1[0] ? 8'hxx : p1[15:8], m1[1] ? 8'hxx : p1[7:0]};
	m1 = pin[1:0];
	v1 = rd_on;
	if (rd_on) begin p1 = mem[at(bb, col)]; col = col + 1; end
end
endmodule

module x68k_sdram_tb;
parameter PH    = 7000;                // SDRAM_CLK's phase, ps (de25/core_mhz)
parameter N     = 20000;               // accesses
parameter SEED  = 1;
localparam T = 12500;
reg clk = 1, ck = 0;
always #(T/2) clk = ~clk;
initial begin #(PH); ck = 1; forever #(T/2) ck = ~ck; end

integer s = SEED, fails = 0, checks = 0, n, i, r, len;
reg         rstn = 0, rd = 0, wr = 0, refr = 0;
reg  [15:0] hi = 0;                    // addr_high: 24 address bits less 8
reg   [7:0] bgn = 0, fin = 0;
reg   [1:0] be = 0;
wire  [7:0] arc, awc;
wire [15:0] rdat, dq;
reg  [15:0] wdat = 0;
wire        de, busy, done, ras, cas, we, cs, qh, ql, cke, b1, b0;
wire [12:0] a;
SDRAMC dut(.PMEMCKE(cke), .PMEMCS_N(cs), .PMEMRAS_N(ras), .PMEMCAS_N(cas), .PMEMWE_N(we), .PMemUdq(qh), .PMemLdq(ql), .PMEMBA1(b1),
	.PMEMBA0(b0), .PMEMADR(a), .PMEMDAT(dq), .addr_high(hi), .bgnaddr(bgn), .endaddr(fin), .bwidth(`X68K_BWIDTH), .addr_rc(arc),
	.addr_wc(awc), .rddat(rdat), .wrdat(wdat), .de(de), .we(be), .rd(rd), .wr(wr), .refrsh(refr), .abort(1'b0), .busy(busy),
	.initdone(done), .clk(clk), .ce(1'b1), .rstn(rstn));
x68k_sdram_chip chip(.clk(ck), .a(a), .ba({b1, b0}), .ncs(cs), .nras(ras), .ncas(cas), .nwe(we), .dqml(ql), .dqmh(qh), .dq(dq));

reg [15:0] m [0:16383];                // 64 blocks of 256 words: 4 banks, 8 rows, 2 blocks of columns
reg [15:0] src [0:255];                // the cache the controller writes from and its byte enables, one clock behind
reg  [1:0] sbe [0:255];                // addr_wc. The burst runs one word past endaddr: that word's enables are 0
reg        seen [0:127];
wire [5:0] blk = {hi[15:14], hi[3:0]};
wire [7:0] at = {bgn[7], arc[6:0]};    // the read stays in its block of 128; cachecont takes 7 bits of addr_rc
always @(posedge clk) begin wdat <= src[awc]; be <= sbe[awc]; end
always @(negedge clk) if (de) begin
	checks = checks + 1; seen[arc[6:0]] = 1;
	if (rdat !== m[{blk, at}]) begin fails = fails + 1; if (fails < 10) $display("%0t: read %h.%h: %h, expected %h", $time, hi, at, rdat, m[{blk, at}]); end
end
task pulse(input integer what);        // 0 read, 1 write, 2 refresh: a level of one clock, then busy
	begin
		@(posedge clk); #1000 rd = what == 0; wr = what == 1; refr = what == 2;
		@(posedge clk); #1000 rd = 0; wr = 0; refr = 0;
		@(posedge clk); #1000; while (busy) begin @(posedge clk); #1000; end
	end
endtask
initial begin
	for (i = 0; i < 256; i = i + 1) begin src[i] = 0; sbe[i] = 0; end
	#(20 * T); rstn = 1; wait (done); @(posedge clk); #1000; while (busy) begin @(posedge clk); #1000; end
	if (chip.init_ref < 8 || chip.n_mrs != 1 || $time < 200000000) begin fails = fails + 1; $display("start-up: %0d refreshes, MRS %0d, %0t ps", chip.init_ref, chip.n_mrs, $time); end
	for (n = 0; n < 64; n = n + 1) begin   // all words once, block by block
		hi = {n[5:4], 10'd0, n[3:0]}; bgn = 0; fin = 255;
		for (i = 0; i < 256; i = i + 1) begin src[i] = $random(s); sbe[i] = 3; m[{n[5:0], i[7:0]}] = src[i]; end
		pulse(1);
	end
	for (n = 0; n < N; n = n + 1) begin
		r = $random(s); hi = {r[1:0], 10'd0, r[5:2]}; #1;   // blk follows hi
		case (r[8:6])
			0, 1: begin                     // a write of some words with byte enables
				bgn = r[16:9]; len = r[17] ? 0 : r[21:18]; fin = (bgn + len > 255) ? 255 : bgn + len;
				for (i = 0; i < 256; i = i + 1) sbe[i] = 0;
				for (i = bgn; i <= fin; i = i + 1) begin
					src[i] = $random(s);
					sbe[i] = $random(s);
					if (sbe[i][0]) m[{blk, i[7:0]}][7:0] = src[i][7:0]; if (sbe[i][1]) m[{blk, i[7:0]}][15:8] = src[i][15:8];
				end
				pulse(1);
			end
			2: pulse(2);
			default: begin                  // a block of 128 from any word, wrapping: endaddr is bgnaddr, as cachecont asks
				bgn = r[16:9]; fin = bgn; for (i = 0; i < 128; i = i + 1) seen[i] = 0;
				pulse(0);
				repeat (3) @(posedge clk);
				for (i = 0; i < 128; i = i + 1) if (!seen[i]) begin fails = fails + 1; if (fails < 10) $display("%0t: block %h from %h: word %h missing", $time, hi, bgn, i[7:0]); end
			end
		endcase
	end
	$display("%0s: x68k_sdram, phase %0d ps, seed %0d: %0d words compared, %0d failures, %0d violations, %0d refreshes",
		(fails == 0 && chip.viol == 0 && checks > N) ? "PASS" : "FAIL", PH, SEED, checks, fails, chip.viol, chip.n_ref);
	$finish;
end
initial begin #(64'd400000000000); $display("FAIL: timeout"); $finish; end
endmodule
