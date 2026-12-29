// SPDX-License-Identifier: GPL-3.0-or-later
// The CD's words from the download lane into the core: MegaCD.sv's cdc_wr block as the build reads it (cdw_block.vh,
// tb/de25/megacd_cdw.sh), and GHDL's netlists of rtl/MCD/CDC.vhd and CDDA.vhd with rtl/MCD/CDDA_FIFO.v.
`timescale 1ns/1ps
module megacd_cdw_tb;
parameter integer GAP = 5;           // clk_sys cycles between ioctl_wr pulses at the least
parameter integer SLOW = 0;          // extra cycles, as the DE10's link has
parameter integer SECTORS = 2;        // the third waits for the CDDA FIFO to drain, 13 ms
reg clk_sys = 0;
always #9.312 clk_sys = ~clk_sys;

reg         ioctl_wr = 0;
reg  [15:0] ioctl_data = 0;
reg   [1:0] kind = 0;                // 0 data, 1 subcode, 2 CDDA
wire cdc_dat_download = kind == 0, cdc_sub_download = kind == 1, cdc_cdda_download = kind == 2;
`include "cdw_block.vh"
`ifndef HAVE_WAIT
wire cdc_wait = 0;
`endif

// the sub-CPU's enables, 12.5 MHz from 53.69 MHz, each edge in turn (the study's 2 or 3 clocks apart)
reg ce_n = 0, ce_p = 0, ph = 0; integer acc = 0;
always @(posedge clk_sys) begin
	ce_n <= 0; ce_p <= 0; acc = acc + 25000;
	if (acc >= 53693) begin acc = acc - 53693; if (ph) ce_n <= 1; else ce_p <= 1; ph <= ~ph; end
end

reg rst_n = 0, cs_n = 1, rs = 0, wr_n = 1; reg [7:0] di = 0;
wire [15:1] ra; wire [15:0] rd; wire rwe, int_n;
cdc u(.CLK(clk_sys), .RESET_N(rst_n), .ENABLE(1'b1), .CLKEN_P(ce_p), .CLKEN_N(ce_n), .DI(di), .DO(), .CS_N(cs_n),
	.RS(rs), .RD_N(1'b1), .WR_N(wr_n), .INT_N(int_n), .HDO(), .HRD_N(1'b1), .DTEN_N(), .WAIT_N(), .CD_DI(cdc_d),
	.CD_WR(cdc_wr & (cdc_dat_download | cdc_cdda_download)), .RAM_A_WR(ra), .RAM_A_RD(), .RAM_DI(8'h00), .RAM_DO(rd), .RAM_WE(rwe));
wire ready;
cd_dac a(.CLK(clk_sys), .RST_N(rst_n), .ENABLE(1'b1), .PALSW(1'b0), .CD_DI(cdc_d), .CD_WR(cdc_wr & cdc_cdda_download),
	.FD_DI(11'h400), .FD_WR(1'b0), .WR_READY(ready), .SL(), .SR());

// ASIC.vhd's subcode port looks for a rising edge on every clock
reg sold = 0; integer nsub = 0, errs = 0;
reg [15:0] sent [0:4095]; integer ns = 0;
always @(posedge clk_sys) begin
	sold <= cdc_wr & cdc_sub_download;
	if (cdc_wr & cdc_sub_download & ~sold) begin
		if (cdc_d !== sent[nsub]) begin errs = errs + 1; if (errs < 4) $display("FAIL subcode word %0d", nsub); end
		nsub = nsub + 1;
	end
end
// the decoder's RAM writes: words 6 to 1031 of a sector (12 to 2063), at PT + 2352 on
integer nw = 0; reg [15:0] base;
always @(posedge clk_sys) if (rwe) begin
	if (rd !== sent[nw + 6]) begin errs = errs + 1; if (errs < 4) $display("FAIL CDC word %0d: %h, sent %h", nw, rd, sent[nw + 6]); end
	if (nw == 0) base = {ra, 1'b0};
	else if ({ra, 1'b0} !== base + 16'(nw * 2)) begin errs = errs + 1; if (errs < 4) $display("FAIL CDC address %0d", nw); end
	nw = nw + 1;
end
// the CDDA FIFO's writes: two words each
integer nf = 0; reg fold = 0;
always @(posedge clk_sys) begin
	fold <= a.fifo.WR;
	if (a.fifo.WR & ~fold) begin
		if (a.fifo.DIN !== {sent[nf + 1], sent[nf]}) begin errs = errs + 1; if (errs < 4) $display("FAIL CDDA word %0d: %h", nf, a.fifo.DIN); end
		nf = nf + 2;
	end
end

integer seed = 9, i, k, s;
time t0, tw;
task regwr(input [3:0] ar, input [7:0] v); begin
	@(posedge clk_sys); rs <= 0; di <= ar; cs_n <= 0; wr_n <= 0; repeat (12) @(posedge clk_sys); wr_n <= 1; repeat (12) @(posedge clk_sys);
	rs <= 1; di <= v; wr_n <= 0; repeat (12) @(posedge clk_sys); wr_n <= 1; cs_n <= 1; repeat (12) @(posedge clk_sys);
end endtask
// the player: a word, then the next GAP cycles later at the soonest and in the first cycle that sees ioctl_wait low
task play(input integer n); begin
	for (k = 0; k < n; k = k + 1) begin
		ioctl_wr <= 1; ioctl_data <= sent[k];
		@(posedge clk_sys) ioctl_wr <= 0;
		repeat (GAP - 1 + SLOW) @(posedge clk_sys);
		while (cdc_wait) @(posedge clk_sys);
	end
end endtask
initial begin
	repeat (20) @(posedge clk_sys); rst_n <= 1; repeat (20) @(posedge clk_sys);
	regwr(4'hA, 8'h84);              // CTRL0: DECEN, WRRQ
	for (s = 0; s < SECTORS; s = s + 1) begin
		for (i = 0; i < 1176; i = i + 1) sent[i] = $random(seed);
		kind = 0; nw = 0; t0 = $time; play(1176); tw = $time - t0; repeat (40) @(posedge clk_sys);
		if (nw != 1026) begin errs = errs + 1; $display("FAIL sector %0d: %0d words into the CDC RAM, 1026 expected", s, nw); end
		for (i = 0; i < 48; i = i + 1) sent[i] = $random(seed);
		kind = 1; nsub = 0; play(48); repeat (40) @(posedge clk_sys);
		if (nsub != 48) begin errs = errs + 1; $display("FAIL subcode %0d: %0d words, 48 expected", s, nsub); end
		for (i = 0; i < 1176; i = i + 1) sent[i] = $random(seed);
		if (!ready) begin errs = errs + 1; $display("FAIL CDDA not ready for sector %0d", s); end
		kind = 2; nf = 0; nw = 0; play(1176); repeat (40) @(posedge clk_sys);
		if (nf != 1176) begin errs = errs + 1; $display("FAIL CDDA %0d: %0d words, 1176 expected", s, nf); end
		if (s + 1 < SECTORS) while (!ready) @(posedge clk_sys);
	end
	$display("a data sector in %0d us, %0d cycles a word", tw / 1000, tw * 1000 / 18624 / 1176);
	if (errs) $display("FAILED megacd_cdw: %0d errors", errs); else $display("PASS megacd_cdw: %0d sectors of data and CDDA, subcode", SECTORS);
	$finish(0);
end
endmodule
