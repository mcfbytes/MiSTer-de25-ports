// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv (Sorgelig's v2.1 with parameters) on a strict chip at pin level (tb/de25/sdram_v21.sh). A request made
// during the start-up, then random byte and word traffic with idle gaps, against a copy of the memory. PACE = 0: the user
// waits for `ready`, as AcornElectron, FM-7 and CoCo2 do; PACE = n: a request every n clocks, the word taken TAKE clocks
// after it is raised and `ready` not looked at, as BK0011M does.
`timescale 1ps/1ps
module sdram_v21_tb;
parameter integer T = 62500, P = 31250;              // the controller's clock; SDRAM_CLK's phase
parameter integer REFRESH = 58, WR_IDLE = 2, EARLY = 1;
parameter integer DO = 3000, DC = 2300, DI = 1200;   // register to pin; SDRAM clock path less the controller's; pin to register
parameter integer PACE = 0, TAKE = 0, N = 20000, SEED = 1, T_AC = 8000, MAXIDLE = 300;

reg clk = 0; always #(T/2) clk = ~clk;
reg sdclk = 0; always @(clk) sdclk <= #(P + DC) clk;

reg         init = 1, rd = 0, we = 0;
reg  [24:0] addr = 0;
reg  [15:0] din = 0;
reg   [1:0] wtbt = 0;
wire [15:0] dout; wire ready;
wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, CKE;
`ifdef V21_REF
sdram_v21_ref dut
`else
sdram #(.REFRESH(REFRESH[13:0]), .WR_IDLE(WR_IDLE[3:0]), .EARLY(EARLY)) dut
`endif
	(.init(init), .clk(clk), .SDRAM_DQ(dqf), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA),
	.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(CKE), .wtbt(wtbt),
	.addr(addr), .dout(dout), .din(din), .we(we), .rd(rd), .ready(ready));

// the pins, delayed to and from the chip
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
sdram_v21_model #(.T_AC(T_AC)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p),
	.we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

// 4096 bytes spread over the banks, rows and columns
reg [7:0] mem [0:4095];
function [24:0] place(input [11:0] i); place = {i[11:10], i[9:7], 3'd0, i[6:4], i[3:1], 7'd0, i[9:7], i[0]}; endfunction

integer n = 0, bad = 0, lat, min_rd = 99, min_wr = 99, worst = 0, seed = SEED, i, k, reads0;
reg hit = 0;                                         // the last access was a read of the same word
reg [11:0] last = 0;
task fail(input string s); begin bad = bad + 1; if (bad < 8) $display("  %s at %0t ps", s, $time); end endtask
task check(input [11:0] a); begin
	if (dout !== {mem[a ^ 12'd1], mem[a]})
		fail($sformatf("READ %h: %h, wanted %h%h", a, dout, mem[a ^ 12'd1], mem[a]));
end endtask
task access(input wr, input [11:0] a, input [15:0] d, input [1:0] m); begin
	@(posedge clk); #1;
	addr = place(a); din = d; wtbt = m; we = wr; rd = ~wr;
	hit = ~wr & hit & (a[11:1] == last[11:1]);
	reads0 = chip.reads;
	if (wr) begin
		if (m == 0) mem[a] = d[7:0];
		else begin if (m[0]) mem[{a[11:1], 1'b0}] = d[7:0]; if (m[1]) mem[{a[11:1], 1'b1}] = d[15:8]; end
	end
	n = n + 1;
	if (PACE == 0) begin
		@(posedge clk); #1; we = 0; rd = 0;
		lat = 0;
		while (!ready && lat < 200) begin @(posedge clk); #1; lat = lat + 1; end
		if (lat >= 200) fail("no ready");
		if (hit) begin if (lat != 0 || chip.reads != reads0) fail("the word already held was read again"); end
		else if (wr) begin if (lat < min_wr) min_wr = lat; end
		else if (lat < min_rd) min_rd = lat;
		if (lat > worst) worst = lat;
		if (!wr) check(a);
	end
	else for (k = 1; k <= PACE - 1; k = k + 1) begin
		@(posedge clk);
		if (k == TAKE && !wr) check(a);
		#1; if (k == TAKE) begin we = 0; rd = 0; end
	end
	hit = ~wr; last = a;
end endtask

reg [11:0] a; reg [31:0] r;
initial begin
	for (i = 0; i < 4096; i = i + 1) mem[i] = 8'hxx;
	repeat (20) @(posedge clk); #3 init = 0;
	if (PACE == 0) begin                              // a request in the start-up is done, and `ready` waits for it
		repeat (1000) @(posedge clk); #1; addr = place(12'd5); din = 16'h00A5; we = 1; mem[5] = 8'hA5;
		@(posedge clk); #1; we = 0;
		wait (ready); if (chip.writes == 0 && dut.command != 3'b100) fail("ready before the write of the start-up");
		repeat (4) @(posedge clk);
	end
	else repeat (21000) @(posedge clk);
	for (i = 0; i < 4096; i = i + 1) if (i != 5) access(1, i[11:0], {8'h77, i[7:0] ^ {i[10:8], 5'h1b}}, 2'b00);
	for (i = 0; i < 4096; i = i + 1) access(0, i[11:0], 16'd0, 2'b00);
	for (i = 0; i < N; i = i + 1) begin
		r = $random(seed); a = r[3] ? last ^ 12'd1 : r[27:16];
		case (r[2:0])
			0, 1: access(1, a, $random(seed), 2'b00);
			2:    access(1, {a[11:1], 1'b0}, $random(seed), 2'b11);
			3:    access(1, {a[11:1], 1'b0}, $random(seed), r[4] ? 2'b01 : 2'b10);
			default: access(0, a, 16'd0, 2'b00);
		endcase
		r = $random(seed);
		if (r[3:0] == 0) repeat (r[31:8] % MAXIDLE) @(posedge clk);
	end
	for (i = 0; i <= 2 * REFRESH + 10; i = i + 1) begin   // a read at every distance from a refresh, the forced one included
		repeat (i) @(posedge clk);
		access(0, {i[10:0], 1'b0}, 16'd0, 2'b00);
	end
	repeat (8 * REFRESH) @(posedge clk);              // and idle: the forced refresh alone
	if (PACE == 0 && (min_rd != 6 || min_wr != 3)) fail($sformatf("latency %0d and %0d clocks, v2.1 has 6 and 3", min_rd, min_wr));
	if (bad == 0 && chip.errors == 0 && clash == 0 && chip.refreshes > 8 + N / 100)
		$display("PASS T %0d P %0d DC %0d DI %0d REFRESH %0d WR_IDLE %0d EARLY %0d: %0d accesses, read %0d write %0d clocks, worst %0d, longest refresh gap %0d ns",
			T, P, DC, DI, REFRESH, WR_IDLE, EARLY, n, min_rd, min_wr, worst, chip.worst / 1000);
	else $display("FAIL T %0d P %0d DC %0d DI %0d: %0d bad, chip %0d, clash %0d, longest refresh gap %0d ns", T, P, DC, DI, bad, chip.errors, clash, chip.worst / 1000);
	$finish;
end
endmodule
