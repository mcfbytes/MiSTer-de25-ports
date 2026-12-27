// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/x68k_lock.sh cache: upstream's memcont and the port's on one stream of CPU, video, fast clear and disk requests.
// One SDRAM, driven by upstream's pins, answers both. The pins, the acknowledges and the data must be equal: the pins,
// video and disk buffer side at each 80 MHz edge, the CPU's data at the 40 MHz edges, where it is sampled.
`timescale 1ns/1ps
module x68k_lock_tb;
parameter N    = 200000;               // 80 MHz clocks
parameter SEED = 1;

reg rclk = 0, sclk = 0, mid = 0;
// mid: this 80 MHz edge is not one of 40 MHz. Both clocks rise before any register of either domain changes
always begin #6.25; mid = sclk; sclk = ~sclk; #0; #0; rclk = 1; #6.25; rclk = 0; end

integer s = SEED;
function [31:0] rnd(input integer dummy);   // the low bits of one $random follow its high bits
	reg [31:0] a, b;
	begin a = $random(s); b = $random(s); rnd = {a[26:11], b[26:11]}; end
endfunction

reg         rstn = 0;
reg  [23:0] ba = 0;
reg  [15:0] bd = 0, bm = 0;
reg         brd = 0;
reg   [1:0] bwr = 0, brmw = 0;
reg  [23:0] ga [0:7];
reg   [7:0] grd = 0;
reg  [23:8] gc [0:3];
reg   [3:0] gcl = 0;
reg   [1:0] gmode = 0;
reg  [23:0] fa = 24'hc00000;
reg  [15:0] fd = 0, fecd = 0;
reg         fw = 0, fecr = 0, fecw = 0;
reg  [13:0] flen = 14'h0fff;
reg  [15:0] fech = 16'hd000;
integer     i;
initial begin for (i = 0; i < 8; i = i + 1) ga[i] = 0; for (i = 0; i < 4; i = i + 1) gc[i] = 0; end

`define PORTS(P) \
	.b_addr(ba), .b_wdat(bd), .b_rd(brd), .b_wr(bwr), .b_rmw(brmw), .b_rmwmsk(bm), .b_csaddr(17'd0), .b_cdaddr(17'd0), .b_cplane(4'd0), \
	.b_cpy(1'b0), .g00_addr(ga[0]), .g01_addr(ga[1]), .g02_addr(ga[2]), .g03_addr(ga[3]), .g10_addr(ga[4]), .g11_addr(ga[5]), \
	.g12_addr(ga[6]), .g13_addr(ga[7]), .g00_rd(grd[0]), .g01_rd(grd[1]), .g02_rd(grd[2]), .g03_rd(grd[3]), .g10_rd(grd[4]), \
	.g11_rd(grd[5]), .g12_rd(grd[6]), .g13_rd(grd[7]), .t0_addr(22'd0), .t0_rd(1'b0), .t1_addr(22'd0), .t1_rd(1'b0), \
	.g0_caddr(gc[0]), .g1_caddr(gc[1]), .g2_caddr(gc[2]), .g3_caddr(gc[3]), .g0_clear(gcl[0]), .g1_clear(gcl[1]), .g2_clear(gcl[2]), \
	.g3_clear(gcl[3]), .gmode(gmode), .fde_addr(fa), .fde_wdat(fd), .fde_wr(fw), .fde_tlen(flen), .fec_wdat(fecd), .fec_addrh(fech), \
	.fec_rd(fecr), .fec_wr(fecw), .sclk(sclk), .sys_ce(1'b1), .vclk(rclk), .vid_ce(1'b1), .fclk(sclk), .fd_ce(1'b1), .rclk(rclk), \
	.ram_ce(1'b1), .rstn(rstn), \
	.PMEMRAS_N(P``cmd[2]), .PMEMCAS_N(P``cmd[1]), .PMEMWE_N(P``cmd[0]), .PMEMUDQ(P``dqm[1]), .PMEMLDQ(P``dqm[0]), .PMEMBA1(P``b[1]), \
	.PMEMBA0(P``b[0]), .PMEMADR(P``a), .PMEMDAT(P``dq), .b_rdat(P``brq), .b_ack(P``back), .g00_rdat(P``g0), .g01_rdat(P``g1), \
	.g02_rdat(P``g2), .g03_rdat(P``g3), .g10_rdat(P``g4), .g11_rdat(P``g5), .g12_rdat(P``g6), .g13_rdat(P``g7), .fde_rdat(P``fq), \
	.fec_addr(P``feca), .fec_rdat(P``fecq), .fec_we(P``fecwe), .fec_busy(P``fecbusy), .initdone(P``init)
`define WIRES(P) \
	wire [2:0] P``cmd; wire [1:0] P``dqm, P``b; wire [12:0] P``a; wire [15:0] P``dq, P``brq, P``g0, P``g1, P``g2, P``g3, P``g4, P``g5, P``g6, P``g7; \
	wire [15:0] P``fq, P``fecq; wire P``back, P``fecwe, P``fecbusy, P``init; wire [7:0] P``feca;
`WIRES(u)
`WIRES(p)
u_memcont up  (`PORTS(u));
p_memcont dut (`PORTS(p));

// the SDRAM: CL2, full-page bursts, the word of a READ sampled three clocks after its command left the controller
reg [15:0] mem [0:2**24-1];
reg [12:0] row [0:3];
reg        ron = 0, won = 0, v1 = 0, v2 = 0;
reg  [1:0] bb = 0;
reg  [8:0] col = 0;
reg [15:0] q1, q2;
function [15:0] fresh(input [23:0] a); fresh = a[15:0] * 16'd40503 ^ a[23:8]; endfunction   // what a cell holds before a write
assign udq = v2 ? q2 : 16'bz;
assign pdq = v2 ? q2 : 16'bz;
integer reads = 0, writes = 0;
always @(posedge rclk) begin
	v2 <= v1; q2 <= q1;
	case (ucmd)
		3'b011: row[ub] = ua;
		3'b101: begin ron = 1; won = 0; bb = ub; col = ua[8:0]; reads = reads + 1; end
		3'b100: begin won = 1; ron = 0; bb = ub; col = ua[8:0]; writes = writes + 1; end
		3'b110, 3'b010: begin ron = 0; won = 0; end
		default: ;
	endcase
	v1 <= ron;
	if (ron || won) begin
		q1 = mem[{bb, row[bb], col}]; if (q1 === 16'hxxxx) q1 = fresh({bb, row[bb], col});
		if (won) begin
			if (!udqm[0]) q1[7:0] = udq[7:0]; if (!udqm[1]) q1[15:8] = udq[15:8];
			mem[{bb, row[bb], col}] = q1;
		end
		col = col + 1;
	end
end

// the compare
integer diffs = 0, checks = 0, cpu_rd = 0, cpu_wr = 0, cpu_rmw = 0, fecs = 0, clears = 0, und8 = 0, und16 = 0, xs = 0, n = 0;
reg     fe_undef = 0;
task undef(input integer w);           // from a5_tdp: port h reads a word being written at a middle edge
	if (w == 16) begin und16 = und16 + 1; fe_undef = 1; end else und8 = und8 + 1;
endtask
integer ww = 0, eq8 = 0, eq16 = 0;
reg     fe_same = 0;
task same(input integer w);            // the same at a common edge: it counts from the middle edge on
	if (w == 16) begin eq16 = eq16 + 1; fe_same = 1; end else eq8 = eq8 + 1;
endtask
task both(input integer w); ww = ww + 1; endtask
task cmp(input [31:0] u, input [31:0] p, input [8*8-1:0] what);
	begin
		checks = checks + 1;
		if (^u === 1'bx) begin xs = xs + 1; if (xs < 4) $display("unknown %0t %0s: %b", $time, what, u); end
		if (u !== p) begin diffs = diffs + 1; if (diffs < 8) $display("DIFF %0t %0s: upstream %h, port %h", $time, what, u, p); end
	end
endtask
always @(posedge rclk) if (n > 20) begin
	cmp({ucmd, udqm, ub, ua}, {pcmd, pdqm, pb, pa}, "pins");
	if (won || ucmd == 3'b100) cmp(udq, pdq, "dq");   // nobody drives it at other times, but for the model
	cmp({uback, ufecwe, ufecbusy, uinit, ufeca}, {pback, pfecwe, pfecbusy, pinit, pfeca}, "acks");
	if (ufecwe) cmp(ufecq, pfecq, "fec");
	cmp({ug0, ug1}, {pg0, pg1}, "g00 g01"); cmp({ug2, ug3}, {pg2, pg3}, "g02 g03");
	cmp({ug4, ug5}, {pg4, pg5}, "g10 g11"); cmp({ug6, ug7}, {pg6, pg7}, "g12 g13");
	if (!mid) begin
		if (uback && brd) cmp(ubrq, pbrq, "cpu data");
		if (!fe_undef) cmp(ufq, pfq, "fde");   // the one reader that may see the undefined half (NOTES.md, "Block RAM")
		fe_undef = 0;
	end
	else if (fe_same) begin fe_undef = 1; fe_same = 0; end
end

// the CPU: blocks of 128 words in five regions. As on the 68000's bus the address stands two clocks before the strobes,
// and the next cycle waits for the end of the acknowledge: without either, upstream's own answer is the last word's
integer   st = 0, gap = 5;
reg [31:0] r = 0;
always @(posedge sclk) if (uinit) begin
	if (st == 0) begin
		if (gap > 0) gap = gap - 1;
		else begin
			r = rnd(0);
			#1;
			// the next word, the same block or word, or a new one: more blocks than the 16 cache entries, so they are replaced
			if (r[31:29] == 0) ba = ba + 1;
			else if (r[31:29] < 4) ba = {ba[23:7], r[14:8]};
			else if (r[31:29] > 4) case (r[2:0])
				0, 1, 2: ba = {12'h000, r[7:3], r[14:8]};                  // served before the video
				3, 4:    ba = ga[r[5:3]] & 24'hfffe00 | {r[6], r[14:7]};   // a displayed line
				5:       ba = {12'h024, r[7:3], r[14:8]};
				6:       ba = {12'h802, r[7:3], r[14:8]};
				7:       ba = {gc[r[4:3]], r[14:7]};
			endcase
			bd = $random(s); bm = $random(s);
			case (r[17:16])
				0, 1: cpu_rd = cpu_rd + 1;
				2: cpu_wr = cpu_wr + 1;
				3: cpu_rmw = cpu_rmw + 1;
			endcase
			gap = r[21:20] == 0 ? r[27:22] : r[23:22];
			st = 4;
		end
	end
	else if (st == 4) st = 5;
	else if (st == 5) begin
		#1 case (r[17:16])
			0, 1: brd = 1;
			2: bwr = r[19:18] == 0 ? 2'b11 : r[19:18];
			3: brmw = r[19:18] == 0 ? 2'b11 : r[19:18];
		endcase
		st = 1;
	end
	else if (st == 6) begin if (!uback) st = 0; end
	else if (st == 1) begin if (uback) begin st = r[28] ? 2 : 3; if (!r[28]) begin #1 brd = 0; bwr = 0; brmw = 0; st = 6; end end end
	else begin #1 brd = 0; bwr = 0; brmw = 0; st = 6; end
end

// video: lines of 512 words, eight clocks a word; the planes on one line or apart, sometimes off
integer x = 0;
reg [31:0] v = 0;
always @(posedge rclk) if (uinit) begin
	x = x + 1;
	#1;
	if (x[11:0] == 0) begin
		v = rnd(0);
		for (i = 0; i < 8; i = i + 1) ga[i] = {11'h038, (v[29:28] == 0) ? v[i +: 4] : v[i / 4 * 4 +: 4], 9'd0};
		grd = v[31:30] == 0 ? v[15:8] : 8'hff;
	end
	else if (x[2:0] == 0) for (i = 0; i < 8; i = i + 1) ga[i][8:0] = ga[i][8:0] + 1;
	if (x[12:0] == 13'h1200) begin
		v = rnd(0); gcl = v[3:0] & {4{v[6]}}; if (|gcl) clears = clears + 1;
		for (i = 0; i < 4; i = i + 1) gc[i] = {11'h038, v[7] ? v[11:8] : v[12 + i +: 4], v[20]};
	end
end

// the floppy's caches: the head runs through a track, writes at times, and moves; and the FEC buffer's transfers
integer f = 0, fg = 100;
reg [31:0] h = 0;
always @(posedge sclk) if (uinit) begin
	f = f + 1;
	#1 fw = 0; fd = $random(s);
	if (f[3:0] == 0) begin
		h = rnd(0);
		if (h[31:22] == 0) fa = {8'hc0, h[1:0], h[7:2] & flen[13:8], h[15:8]};
		else fa[13:0] = fa[13:0] >= flen ? 14'd0 : fa[13:0] + 1;
	end
	else if (f[3:0] == 8) fw = h[21:20] == 0;
	if (fg > 0) fg = fg - 1;
	else if (!fecr && !fecw && !ufecbusy) begin h = rnd(0); fech = {10'h340, h[9:4]}; fecs = fecs + 1; if (h[0]) fecr = 1; else fecw = 1; fg = 6; end
	else if (fecr || fecw) begin fecr = 0; fecw = 0; fg = 200 + h[18:10]; end
end
always @(posedge rclk) fecd <= {ufeca, ~ufeca} ^ {fech[7:0], 8'h5a};

initial begin
	repeat (40) @(posedge sclk); #1 rstn = 1;
end
always @(posedge rclk) begin
	n = n + 1;
	if (n == N) begin
		$display("%0s: x68k_cache, seed %0d, %0d compares (%0d of an unknown value), %0d differences; CPU %0d reads %0d writes %0d mask writes, %0d SDRAM reads %0d writes, %0d clears, %0d FEC, undefined half met %0d times (cache) %0d (floppy), at a common edge %0d and %0d, two writes at once %0d",
			(diffs == 0 && cpu_rd > (N - 20000) / 800 && cpu_wr > (N - 20000) / 1600 && cpu_rmw > (N - 20000) / 1600 && xs == 0) ? "PASS" : "FAIL", SEED, checks, xs, diffs, cpu_rd, cpu_wr, cpu_rmw,
			reads, writes, clears, fecs, und8, und16, eq8, eq16, ww);
		$finish;
	end
end
endmodule
