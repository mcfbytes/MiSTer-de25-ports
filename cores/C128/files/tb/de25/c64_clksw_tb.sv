// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/pll.sv's PAL/NTSC switch with rtl/sdram.v, a strict chip, c128.sv's DDR hold and its mem_on text (c64_text.vh,
// cut out of c64.sv by c64_clksw.sh), under the core's reads and writes and a download: no short clock pulse, clk_sys
// edges on clk64's, no switch with a DDR read owed, `locked` low across a switch only, the rate that was asked for, and
// every byte of the SDRAM kept, the one the loader had just taken included.
`timescale 1ps/1ps
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule

module c64_clksw_tb;
parameter integer SWITCHES = 8, SEED = 1, VID = 1234, DS0 = 0, DS1 = 0, DS2 = 0, DO = 3000, DC = 3300, DI = 1500;
reg clk50 = 0; initial begin #777777; forever #10000 clk50 = ~clk50; end   // no edge before the release
reg rst_ntsc = 1, ntsc = 0;
initial #1500000 rst_ntsc = 0;
wire clk, clk_sys, clk_ph, clk48, quiesce, parked, locked, ready, mem_open, io_cycle;
wire pll_locked = locked, sdram_ready = ready;   // the names in c64.sv
`include "c64_text.vh"
reg  ddr_idle = 0;
pll dut_pll(.refclk(clk50), .refclk_ntsc(clk50), .rst_ntsc(rst_ntsc), .ntsc(ntsc), .parked(parked), .ddr_idle(ddr_idle),
	.quiesce(quiesce), .outclk_0(clk), .outclk_1(clk_sys), .outclk_2(clk_ph), .outclk_3(clk48), .locked(locked));
defparam dut_pll.pll_vid.START = VID;
defparam dut_pll.mux_64.DSEL = DS0;
defparam dut_pll.mux_sys.DSEL = DS1;
defparam dut_pll.mux_sdr.DSEL = DS2;
reg sdclk = 0; always @(clk_ph) sdclk <= #(DC) clk_ph;

// ---- c64.sv's DDR hold, with a memory that answers a read 5 to 60 clocks later, or 600: longer than the
// SDRAM controller takes to park
reg  [1:0] quiesce_s = 0; reg ddr_hold = 0; reg [8:0] owed = 0; reg rd = 0, rdy = 0;
integer    lag = 0, wrongsw = 0, seed2 = SEED + 77;
wire       rd_out = rd & ~ddr_hold;
always @(posedge clk_sys) begin
	quiesce_s <= {quiesce_s[0], quiesce};
	ddr_hold  <= quiesce_s[1] & (ddr_hold | ~rd);
	owed      <= owed + (rd_out ? 9'd4 : 9'd0) - {8'd0, rdy};
	ddr_idle  <= ddr_hold && (owed == 0);
	rdy <= 0;
	if (rd_out) begin rd <= 0; lag <= $unsigned($random(seed2)) % 4 == 0 ? 600 : 5 + $unsigned($random(seed2)) % 56; end
	else if (lag > 0) lag <= lag - 1;
	else if (owed > {8'd0, rdy}) rdy <= 1;
	else if ($unsigned($random(seed2)) % 8 == 0) rd <= 1;
end
always @(dut_pll.sel) if ($time > 0 && (owed != 0 || !parked)) wrongsw = wrongsw + 1;

reg         refresh = 0, ce = 0, we = 0;
reg  [24:0] addr = 0;
reg   [7:0] din = 0;
wire  [7:0] dout;
reg         l_ce = 0;
reg  [24:0] l_addr = 0;
reg   [7:0] l_din = 0;
wire [15:0] dqf; wire [12:0] A; wire [1:0] BA, DQM; wire nCS, nWE, nRAS, nCAS;
sdram ram(.sd_addr(A), .sd_data(dqf), .sd_ba(BA), .sd_cs(nCS), .sd_we(nWE), .sd_ras(nRAS), .sd_cas(nCAS), .sd_clk(),
	.sd_dqm(DQM), .init(~mem_on), .clk(clk), .clk_ph(clk_ph), .ready(ready), .parked(parked),
	.addr(io_cycle ? l_addr : addr), .din(io_cycle ? l_din : din), .dout(dout), .refresh(refresh),
	.ce(io_cycle ? l_ce : ce), .we(io_cycle ? 1'b1 : we));
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQM) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) DQM; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
initial #1 begin   // the power-up level, which makes no event
	A_p = A; BA_p = BA; DQM_p = DQM; {nCS_p, nWE_p, nRAS_p, nCAS_p} = {nCS, nWE, nRAS, nCAS};
end
always @(ram.dq_oe, ram.dq_o) begin oe_p <= #(DO) ram.dq_oe; o_p <= #(DO) ram.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
c64_sdram_model #(.REF_GAP(7800000)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p), .we_n(nWE_p), .ba(BA_p),
	.a(A_p), .dqm(DQM_p), .dq(dqc));
initial chip.gapcheck = 0;   // a start-up has no refresh until its end; c64_sdram_tb.sv checks the gap
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;

integer bad = 0, runt = 0, skew = 0, rate = 0, drops = 0, sw, seed = SEED, reads = 0, k, i;
// runts: both levels at least 7 ns on clk64 and the SDRAM clock (half a period is 7.6), 14 ns on clk_sys
time e0 = 0, e1 = 0, e2 = 0, c64e = 0;
always @(clk)     begin if (e0 > 0 && $time - e0 < 7000)  runt = runt + 1; e0 = $time; end
always @(clk_sys) begin if (e1 > 0 && $time - e1 < 14000) runt = runt + 1; e1 = $time; end
always @(clk_ph)  begin if (e2 > 0 && $time - e2 < 7000)  runt = runt + 1; e2 = $time; end
always @(posedge clk) c64e = $time;
always @(posedge clk_sys) begin : al #1; if (ready && $time - c64e > 2) skew = skew + 1; end
always @(negedge locked) if ($time > 0) drops = drops + 1;

// ---- the core's slots: a free-running cycle of 32 clk_sys clocks as in fpga64_sid_iec.vhd; slot 0 and three of four slots
// 2 are the loader's, the fourth is the refresh, the others are the core's while it is out of reset
reg  [4:0] cyc = 0; reg [1:0] rfsh = 0;
always @(posedge clk_sys) begin cyc <= cyc + 5'd1; if (&cyc) rfsh <= rfsh + 2'd1; end
assign io_cycle = (cyc[4:2] == 3'd0) || (cyc[4:2] == 3'd2 && rfsh != 0);
always @(posedge clk_sys) refresh <= (cyc == 5'd7) && (rfsh == 0);

// ---- c64.sv's loader: a byte is taken at the end of a loader slot and written in the next one. The host sends a byte
// 6 clocks apart at most, on an ioctl_wait 2 clocks old, all through the switches.
reg        io_d = 0, l_req = 0, host = 1;
reg  [1:0] wait_d = 2'b11;
reg  [2:0] gap = 0;
reg  [7:0] l_byte = 0;
reg [14:0] l_n = 0, h_n = 0;
integer    taken_late = 0, seed3 = SEED + 13;
reg  [7:0] lbytes [0:32767];
function [24:0] laddr(input [14:0] n); laddr = {9'd0, n[14:5], 1'b1, n[4:0]}; endfunction   // apart from the core's
always @(posedge clk_sys) begin
	io_d   <= io_cycle;
	wait_d <= {wait_d[0], l_req | ~mem_open};
	if (~io_cycle & io_d & mem_open) if (l_req) begin
		l_req <= 0; l_ce <= 1; l_addr <= laddr(l_n); l_n <= l_n + 1'd1; l_din <= l_byte;
	end
	if (io_cycle) begin
		l_ce <= 0;
		if (l_ce && !lock_s[1]) taken_late <= taken_late + 1;   // the case mem_on is there for
	end
	if (gap != 0) gap <= gap - 1'd1;
	else if (host && !wait_d[1] && h_n < 15'd32000) begin
		gap <= 3'd5; l_req <= 1; l_byte <= $random(seed3); h_n <= h_n + 1'd1;
	end
end
always @(posedge clk_sys) if (gap == 3'd5) lbytes[h_n - 1'd1] <= l_byte;

reg [7:0] shadow [0:(1<<21)-1];
reg       known  [0:(1<<21)-1];
initial for (i = 0; i < (1 << 21); i = i + 1) known[i] = 0;
function [20:0] key(input [24:0] a); key = {a[24:21], a[16:0]}; endfunction
reg [1:0] up = 0; always @(posedge clk_sys) up <= {up[0], locked};
wire run = up[1] & ready;
initial forever begin
	@(posedge clk_sys);
	if (cyc[1:0] == 2'd3) begin
		#1;
		if (run && cyc[4:2] != 0 && cyc[4:2] != 2) begin
			k = $unsigned($random(seed)) % 8;
			addr = {$random(seed)} & 25'h1E1071F; din = $random(seed); we = (k < 3); ce = 1;
			// an access once started is finished before the controller stops: also the last one before a switch
			if (we) begin shadow[key(addr)] = din; known[key(addr)] = 1; end
			@(posedge clk_sys); #1; ce = 0;
			@(posedge clk_sys); @(posedge clk_sys); #1;
			@(posedge clk); #14000;
			if (!we && known[key(addr)]) begin
				reads = reads + 1;
				if (dout !== shadow[key(addr)]) begin bad = bad + 1; if (bad < 4) $display("READ %h: %h, wanted %h at %0t", addr, dout, shadow[key(addr)], $time); end
			end
		end
	end
end
time t0;
initial begin
	wait (run); #300000000;
	for (sw = 0; sw < SWITCHES; sw = sw + 1) begin
		ntsc = ~ntsc;
		#1000000; wait (locked); wait (ready);
		#($unsigned($random(seed)) % 60000000 + 60000000);
		@(posedge clk) t0 = $time; repeat (100) @(posedge clk);
		if ($time - t0 !== (ntsc ? 1527800 : 1586000)) rate = rate + 1;
		if (quiesce) rate = rate + 1;
	end
	host = 0; #10000000;   // the last byte is in the chip
	if (l_req || l_n != h_n || l_n < 1000) begin bad = bad + 1; $display("LOADER %0d bytes sent, %0d taken", h_n, l_n); end
	for (i = 0; i < l_n; i = i + 1) if (chip.mem[laddr(i)][7:0] !== lbytes[i]) begin
		bad = bad + 1; if (bad < 4) $display("LOADER byte %0d: %h, wanted %h", i, chip.mem[laddr(i)][7:0], lbytes[i]);
	end
	if (bad == 0 && taken_late > 0 && runt == 0 && skew == 0 && wrongsw == 0 && rate == 0 && drops == SWITCHES && chip.errors == 0 && reads > 500)
		$display("PASS VID %0d DS %0d/%0d/%0d: %0d switches, %0d reads, %0d bytes loaded, %0d of them taken before and written after a lock loss",
		VID, DS0, DS1, DS2, SWITCHES, reads, l_n, taken_late);
	else $display("FAIL VID %0d DS %0d/%0d/%0d: bad %0d runt %0d skew %0d early %0d rate %0d drops %0d chip %0d reads %0d late %0d",
		VID, DS0, DS1, DS2, bad, runt, skew, wrongsw, rate, drops, chip.errors, reads, taken_late);
	$finish;
end
initial begin #(64'd4000000000 + 64'd1000000000 * SWITCHES) $display("FAIL timeout"); $finish; end
endmodule
