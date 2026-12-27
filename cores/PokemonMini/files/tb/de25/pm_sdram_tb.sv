// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/cart_sdram.sv against tb/de25/pm_sdram_chip.sv, driven as pokemon_mini.sv drives it: a download with strobes
// as close as the OCRAM lane sends them (GAP cycles without wait between two), then reads at the CPU's and the PRC's times.
// plusargs: P the SDRAM_CLK phase, TK and TC the clock's and the commands' way out, TD the data's way back (ps);
// PH 0..3 the CPU enable's place against clk; N reads; KB of download; GAP the lane's; SEED
`timescale 1ps/1ps
module tb;
integer P, TK, TC, TD, PH, N, KB, GAP, SEED;
integer errors = 0, i, k, idle, waits = 0, more;
reg     clk = 0, clk_sys = 0, clk_ph = 0, init = 1;

initial begin
	if (!$value$plusargs("P=%d", P))       P = 7000;
	if (!$value$plusargs("TK=%d", TK))     TK = 3000;
	if (!$value$plusargs("TC=%d", TC))     TC = 3000;
	if (!$value$plusargs("TD=%d", TD))     TD = 2500;
	if (!$value$plusargs("PH=%d", PH))     PH = 0;
	if (!$value$plusargs("N=%d", N))       N = 20000;
	if (!$value$plusargs("KB=%d", KB))     KB = 32;
	if (!$value$plusargs("GAP=%d", GAP))   GAP = 5;
	if (!$value$plusargs("SEED=%d", SEED)) SEED = 1;
end

// one PLL: 40 and 32 MHz share an edge every 125 ns
initial begin #100000; forever begin clk = 1; #12500; clk = 0; #12500; end end
initial begin #100000; forever begin clk_sys = 1; #15625; clk_sys = 0; #15625; end end
always @(clk) clk_ph <= #(P) clk;

wire [15:0] DQ;
wire [12:0] A;
wire  [1:0] BA;
wire        nWE, nRAS, nCAS, nCS, CKE, SCK, DQML, DQMH;
reg         rd_stb = 0, wr_stb = 0;
reg  [24:0] rd_addr = 0, wr_addr = 0;
reg   [7:0] wr_data = 0;
wire  [7:0] rd_data;
wire        wr_busy;

cart_sdram dut
(
	.SDRAM_DQ(DQ), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA), .SDRAM_nCS(nCS), .SDRAM_nWE(nWE),
	.SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CLK(SCK), .SDRAM_CKE(CKE),
	.init(init), .clk(clk), .clk_ph(clk_ph), .clk_sys(clk_sys),
	.rd_stb(rd_stb), .rd_addr(rd_addr), .rd_data(rd_data),
	.wr_stb(wr_stb), .wr_addr(wr_addr), .wr_data(wr_data), .wr_busy(wr_busy)
);

// the pins, each way with its delay
reg         sck_c = 0;
reg   [2:0] cmd_c = 3'b111;
reg  [12:0] A_c = 0;
reg   [1:0] BA_c = 0;
reg  [15:0] din_c = 0, q_f = 0;
reg         oe_f = 0;
wire [15:0] q;
wire        q_oe;
always @(SCK) sck_c <= #(TK) SCK;
always @(nRAS or nCAS or nWE) cmd_c <= #(TC) {nRAS, nCAS, nWE};
always @(A)  A_c   <= #(TC) A;
always @(BA) BA_c  <= #(TC) BA;
always @(DQ) din_c <= #(TC) DQ;
always @(q or q_oe) begin q_f <= #(TD) q; oe_f <= #(TD) q_oe; end
assign DQ = oe_f ? q_f : 16'hZZZZ;
pm_sdram_chip chip(.sck(sck_c), .cmd(cmd_c), .A(A_c), .BA(BA_c), .din(din_c), .q(q), .q_oe(q_oe));

// two drivers of the bus at once
always @(posedge clk) if (dut.dq_oe && oe_f) begin errors = errors + 1; $display("  bus contention at %0t", $time); end

// the CPU side of pokemon_mini.sv: enables from a 3-bit prescaler, the CPU's on every second one
reg   [2:0] pre = 0;
reg         half = 0, bus = 0, download = 1;
reg  [20:0] addr = 21'h1FFFFF;
reg   [7:0] shadow [0:2097151];
always @(posedge clk_sys) begin
	pre <= pre + 3'd1;
	if (pre == 3'd7) half <= ~half;
end
always @(*) begin
	rd_stb  = ~download & (pre == 3'd0);
	rd_addr = {4'd0, addr};
end

function [7:0] pat(input [20:0] x); pat = x[7:0] ^ {x[12:8], 3'b101} ^ x[20:13] ^ 8'h5A; endfunction
// byte n of the download: both bytes of a word, then a word 64 further on, so 32 KB spread over all 2 MB
function [20:0] spread(input integer n); spread = (n / 2) * 128 + ((n / 2) % 64) * 2 + (n % 2); endfunction

reg [20:0] want;
initial begin
	#1;
	pre = PH * 2 + (PH / 2);                         // four places of the enable against the 125 ns pattern
	#400000 init = 0;
	// the download starts at once: the first byte must wait for the chip's start-up
	idle = GAP;
	for (i = 0; i < KB * 1024; i = i + 1) put(spread(i), pat(spread(i)));
	fall;
	repeat (120) @(posedge clk_sys);
	cpu(N);

	// a second download over the word read last: the reads after it must see the new bytes
	for (more = 0; more < 50; more = more + 1) begin
		@(posedge clk_sys); #1 download = 1;
		idle = GAP;
		put(addr, ~shadow[addr]);
		fall;
		repeat (16) @(posedge clk_sys);
		cpu(2);
	end

	if (chip.worst > 7812500.0 + 7 * 25000.0) begin errors = errors + 1; $display("  %0.2f us without a refresh", chip.worst / 1e6); end
	if (chip.writes != KB * 1024 + 50) begin errors = errors + 1; $display("  %0d writes of %0d", chip.writes, KB * 1024 + 50); end
	if (chip.reads == 0 || waits == 0 || nCS !== 1'b0 || CKE !== 1'b1) begin errors = errors + 1; $display("  the bench did not exercise it"); end
	errors = errors + chip.viol;
	$display("%s P=%0d TK=%0d TC=%0d TD=%0d PH=%0d: %0d writes, %0d reads, %0d refreshes, longest gap %0.2f us, %0d errors",
		errors ? "BAD" : "OK ", P, TK, TC, TD, PH, chip.writes, chip.reads, chip.refs, chip.worst / 1e6, errors);
	$finish;
end
initial begin #400000000000; $display("BAD timeout"); $finish; end

// one byte on the lane: GAP clocks without wait since the last strobe, then this one
task put(input [20:0] at, input [7:0] d);
	begin
		while (idle < GAP) begin
			@(posedge clk_sys); #1 wr_stb = 0;
			#15000;                                  // the lane looks at the wait late in the clock
			if (wr_busy) begin idle = 0; waits = waits + 1; end else idle = idle + 1;
		end
		@(posedge clk_sys); #1;
		wr_stb = 1; wr_addr = {4'd0, at}; wr_data = d; shadow[at] = d;
		idle = 0;
	end
endtask

// ioctl_download falls one clock after the last strobe, the byte still on its way
task fall;
	begin
		@(posedge clk_sys); #1 wr_stb = 0;
		@(posedge clk_sys); #1 download = 0;
	end
endtask

// a new address on a falling edge with the CPU's enable. The core uses the byte 500 ns later; here it is due in 250 ns
task cpu(input integer n);
	for (k = 0; k < n; k = k + 1) begin
		@(negedge clk_sys);
		while (!(pre == 3'd7 && half)) @(negedge clk_sys);
		case ($random(SEED) & 3)
			0: if (n > 2) addr = addr ^ 21'd1;                  // the other byte of the word: may come from the kept word
			1: if (n > 2) addr = spread(($random(SEED) & 32'h7FFFFFFF) % (KB * 1024));
			2: if (n > 2) addr = spread((k * 7) % (KB * 1024));
			default: ;                               // the same byte again
		endcase
		want = addr;
		repeat (8) @(negedge clk_sys);               // 250 ns after the change
		if (rd_data !== shadow[want] && ^shadow[want] !== 1'bx) begin
			errors = errors + 1;
			if (errors < 9) $display("  %h: %h, not %h, 250 ns after the address at %0t", want, rd_data, shadow[want], $time);
		end
		@(posedge clk_sys); #1;
	end
endtask
endmodule
