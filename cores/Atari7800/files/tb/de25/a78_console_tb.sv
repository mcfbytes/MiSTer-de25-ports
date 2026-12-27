// SPDX-License-Identifier: GPL-3.0-or-later
// The console (rtl/top.sv) running small programs from the SDRAM: the refresh slots it raises, through de25/rtl/sdram_a5.sv
// and beside it rtl/sdram.sv. Each clock both must give the console the same byte. The chips are plain clocked models.
// With +LN=1 an ARM call is made up behind some of the 6507's writes, and lines are read for it as fast as they come.
`timescale 1ps/1ps
module altddio_out #(parameter extend_oe_disable="",intended_device_family="",invert_output="",lpm_hint="",lpm_type="",
	oe_reg="",power_up_high="",width=1) (input datain_h,datain_l,outclock,output dataout,input aclr,aset,oe,outclocken,sclr,sset);
	assign dataout = 1'b0;
endmodule
module de25_sdram_clk(input clk, output SDRAM_CLK); assign SDRAM_CLK = clk; endmodule

// CL2 at the controller's edges: data stands only at the third clock after READ leaves; counts refreshes and their gaps
module mem16(input clk, input run, input [2:0] cmd, input [12:0] A, input [1:0] BA, output reg [15:0] q,
	output int refs, output int gap);
	reg [15:0] m [0:32767]; reg [12:0] row [0:3]; reg [15:0] d1; reg v1 = 0; int age = 0;
	always @(posedge clk) begin
		v1 <= cmd == 3'b101; d1 <= m[{A[1:0], row[BA]}]; q <= v1 ? d1 : 16'hDEAD;
		if (cmd == 3'b011) row[BA] <= A;
		if (!run) begin refs <= 0; gap <= 0; age <= 0; end
		else begin age <= cmd == 3'b001 ? 0 : age + 1; if (cmd == 3'b001) refs <= refs + 1; if (age > gap) gap <= age; end
	end
endmodule

module tb;
	reg [2:0] n5 = 0; reg [1:0] n4 = 0;
	reg clk = 0, clk_sys = 0, clk_arm = 0;
	// 20 steps of 3492 ps are one clk_sys, 4 clk_vid and 5 clk_arm; all rise together
	int ph = 0;
	always begin #3492; ph = (ph + 1) % 20; clk = (ph % 5) < 2; clk_arm = (ph % 4) < 2; clk_sys = ph < 10; end

	int PROG, DRV; reg init = 1, reset = 1, pause = 0, run = 0, cmp = 0;
	wire tia = PROG != 1; wire [5:0] bs = PROG == 2 ? BANKAR : BANK00;
	wire quiet; int LN;
	wire rd, slot; wire [24:0] ad; wire [7:0] q, qr; wire tia_en;
	Atari7800 main(.clk_sys(clk_sys), .clk_arm(clk_arm), .reset(reset), .loading(1'b0), .pause(pause), .PAL(1'b0), .pal_temp(2'b0),
		.hsc_en(1'b0), .hsc_ram_dout(8'd0), .show_border(1'b0), .show_overscan(1'b0), .bypass_bios(1'b1), .cart_present(1'b1),
		.tia_mode(tia), .cpu_driver(DRV != 0), .cart_xm(8'd0), .cart_read(rd), .cart_ref_slot(slot), .cart_quiet(quiet),
		.ln_en(), .ln_req(), .ln_addr(), .ln_ord(), .ln_tog(1'b0), .ln_w0(32'd0), .ln_w1(32'd0), .cart_out(q), .bios_out(8'd0),
		.cart_addr_out(ad), .cart_flags(16'd0), .cart_mapper(8'd0), .cart_save(8'd0),
		.cart_size(PROG == 0 ? 32'd4096 : PROG == 2 ? 32'd8448 : 32'd16384), .cartram_data(8'd0), .arm_reset(reset),
		.mapper_load_start(1'b0), .mapper_load_addr(25'd0), .mapper_load_valid(1'b0), .mapper_load_data(8'd0), .mapper_load_end(1'b0),
		.fa2_nvram_rdata(8'd0), .fa2_nvram_ready(1'b0), .ddram_busy(1'b0), .ddram_dout(64'd0), .ddram_dout_ready(1'b0),
		.idump(4'd0), .ilatch(2'b11), .tia_stab(1'b0), .tia_en(tia_en), .PAin(8'hFF), .PBin(8'hFF), .force_bs(bs), .mapper_revision(3'd0),
		.cdf_ldx(1'b0), .cdf_ldy(1'b0), .cdf_fetch_offset_enable(1'b0), .cdf_fetch_offset(8'd0), .cdfj_entry(32'd0), .cdfj_stack(32'd0),
		.arm_audio_size_addr(16'd0), .sc(1'b0), .clearval(8'd0), .random(8'd0), .tape_in(2'd0), .fix_sc_cs(1'b0), .use_stereo(1'b0),
		.ps2_key(11'd0), .pokey_irq(1'b0), .minnie_en(1'b0), .minnie_alt(1'b0), .decomb(1'b0), .mapper(6'd0), .pal_load(1'b0),
		.pal_addr(10'd0), .pal_wr(1'b0), .pal_data(8'd0), .blend(1'b0));

	wire [15:0] DQ, DQr, m, mr; wire [12:0] A, Ar; wire [1:0] BA, BAr; wire we, ras, cas, wer, rasr, casr;
	// the calls: 1 to 200 us long, from the 6507's phase 2 of a write; the lines run 1 us past the end, as a miss's tail does
	reg lreq = 0, lt = 0, lseen = 0, call = 0; wire ltog; int lines = 0, owed = 0, left = 0, calls = 0, clash = 0; reg [31:0] cs = 5;
	always @(posedge clk_sys) if (LN != 0 && cmp) begin
		if (left > 0) left <= left - 1; else if (!main.RW && main.pclk0 && cs[31:28] == 0) begin
			left <= 14 + cs[20:9] * 2 / 3; calls <= calls + 1; end
		if (main.pclk0) cs <= cs * 1664525 + 1013904223;
		#1 if (left > 0 && !call) begin force main.arm_call_busy = 1'b1; call = 1; end
		if (left == 0 && call) begin release main.arm_call_busy; call = 0; end
	end
	int tail = 0; always @(posedge clk_arm) begin
		lt <= ltog; lseen <= lt; tail <= call ? 70 : tail > 0 ? tail - 1 : 0;
		if (lt != lseen) owed = owed - 1;
		if (tail > 0 && (owed == 0 || (owed < 8 && lt == ltog))) begin lreq <= ~lreq; lines <= lines + 1; owed = owed + 8; end
	end
	// nothing new is asked for while cart_quiet is up
	reg [24:0] adq; reg qq = 0; always @(posedge clk) begin qq <= quiet; adq <= ad; if (cmp && qq && quiet && adq[24:1] != ad[24:1]) clash <= clash + 1; end
	reg tick = 0; always @(posedge clk_sys) tick <= ~tick;
	sdram #(.INIT_WAIT(14'd100)) dut(.SDRAM_DQ(DQ), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas),
		.SDRAM_CLK(), .SDRAM_DQML(), .SDRAM_DQMH(), .SDRAM_nCS(), .SDRAM_CKE(), .init(init), .clk(clk), .clk_ph(1'b0),
		.ref_slot(reset ? tick : slot), .ref_any(1'b0), .idle(), .ln_en(LN != 0), .ln_stop(1'b0), .quiet(reset | quiet), .ln_req(lreq),
		.ln_addr(18'(lines * 11)), .ln_ord(6'o21), .ln_tog(ltog), .ln_w0(), .ln_w1(), .ch0_addr(ad), .ch0_rd(rd & ~reset), .ch0_wr(1'b0), .ch0_din(8'd0),
		.ch0_dout(q), .ch0_busy());
	sdram_ref rf(.SDRAM_DQ(DQr), .SDRAM_A(Ar), .SDRAM_BA(BAr), .SDRAM_nWE(wer), .SDRAM_nRAS(rasr), .SDRAM_nCAS(casr), .SDRAM_CLK(),
		.SDRAM_DQML(), .SDRAM_DQMH(), .SDRAM_nCS(), .SDRAM_CKE(), .init(init), .clk(clk),
		.ch0_addr(ad), .ch0_rd(rd & ~reset), .ch0_wr(1'b0), .ch0_din(8'd0), .ch0_dout(qr), .ch0_busy());
	assign DQ = m; assign DQr = mr;
	int refs, gap, refsr, gapr;
	mem16 c1(.clk(clk), .run(run), .cmd({ras, cas, we}), .A(A), .BA(BA), .q(m), .refs(refs), .gap(gap));
	mem16 c2(.clk(clk), .run(run), .cmd({rasr, casr, wer}), .A(Ar), .BA(BAr), .q(mr), .refs(refsr), .gap(gapr));

	int diff = 0, late = 0, clks = 0, reads = 0, p2 = 0, away = 0; reg rdq = 0;
	always @(posedge clk) if (cmp) begin
		clks <= clks + 1; rdq <= rd; if (q !== qr) diff <= diff + 1;
		if (rd & ~rdq) begin reads <= reads + 1; if (dut.state != 0 && rf.state == 0) late <= late + 1; end
	end
	always @(posedge clk_sys) if (cmp && main.cpu_ce) begin p2 <= p2 + 1; if (main.AB < 16'h3000) away <= away + 1; end

	reg [7:0] rom [0:65535]; int pc;
	task b(input [7:0] v); rom[pc] = v; pc = pc + 1; endtask
	task b3(input [7:0] x, input [7:0] y, input [7:0] z); b(x); b(y); b(z); endtask
	int k, j, bad = 0;
	task stretch(input string what, input int us); begin
		run = 0; repeat (8) @(posedge clk_sys); run = 1; repeat (us * 14) @(posedge clk_sys); #1;
		$display("  %s: %0d refreshes, %0d needed, upstream %0d, longest gap %0.1f us (upstream %0.1f)", what, refs,
			int'(longint'(us) * 14 * 4 * 17460 / 7812500), refsr, gap * 0.01746, gapr * 0.01746);
		if (refs < int'(longint'(us) * 14 * 4 * 17460 / 7812500) - 1 || gap > 3579) bad = bad + 1;
	end endtask
	initial begin
		if (!$value$plusargs("PROG=%d", PROG)) PROG = 0; if (!$value$plusargs("DRV=%d", DRV)) DRV = 1; if (!$value$plusargs("LN=%d", LN)) LN = 0;
		for (k = 0; k < 65536; k = k + 1) rom[k] = 8'hEA;
		if (PROG != 1) begin
			// 2600: 256 pairs LDA zp / STA zp at odd addresses, 200 lines on WSYNC, some RSYNC at moving places, over again
			pc = 1; b3(8'hA2, 8'hFF, 8'h9A); b(8'hEA); b(8'hEA);
			for (k = 0; k < 256; k = k + 1) begin b(8'hA5); b(8'h80); b(8'h85); b(8'h81); end
			b(8'hA2); b(8'd200); j = pc; b(8'h85); b(8'h02); b(8'hCA); b(8'hD0); b(8'(j - pc - 1));
			for (k = 0; k < 32; k = k + 1) begin b(8'h85); b(8'h03); if (k[0]) b(8'hEA); if (k[1]) begin b(8'hA5); b(8'h80); end end
			b3(8'h4C, 8'h01, 8'hF0);
			for (k = 12'hFFA; k < 4096; k = k + 2) begin rom[k] = 8'h01; rom[k+1] = 8'hF0; end
		end else begin
			// 7800: a display list out of the ROM for every line while ROM code runs, then a loop in RAM with the DMA off
			pc = 0; b3(8'hA2, 8'hFF, 8'h9A); b(8'hA9); b(8'hE0); b(8'h85); b(8'h2C); b(8'hA9); b(8'h00); b(8'h85); b(8'h30);
			b(8'hA9); b(8'h40); b(8'h85); b(8'h3C); b(8'hA9); b(8'h4C); b3(8'h8D, 8'h01, 8'h18); b(8'hA9); b(8'h01); b3(8'h8D, 8'h02, 8'h18);
			b(8'hA9); b(8'h18); b3(8'h8D, 8'h03, 8'h18);
			b(8'hA9); b(8'h06); b(8'h85); b(8'h80); j = pc;                   // 62,000 cycles of nested loops, and the DMA's time
			b(8'hA0); b(8'h00); b(8'hA2); b(8'h00); b(8'hCA); b(8'hD0); b(8'hFD); b(8'h88); b(8'hC0); b(8'hF8); b(8'hD0); b(8'hF6);
			b(8'hC6); b(8'h80); b(8'hD0); b(8'(j - pc - 1));
			b(8'hA9); b(8'h60); b(8'h85); b(8'h3C); b3(8'h4C, 8'h01, 8'h18);
			for (k = 0; k < 100; k = k + 1) begin rom[16'h2000 + 3*k] = 8'h07; rom[16'h2001 + 3*k] = 8'hE2; rom[16'h2002 + 3*k] = 8'h00; end
			for (k = 0; k < 4; k = k + 1) begin rom[16'h2200 + 4*k] = 8'(k*7); rom[16'h2201 + 4*k] = 8'h10; rom[16'h2202 + 4*k] = 8'hD0; rom[16'h2203 + 4*k] = 8'(k*16); end
			rom[16'h2211] = 0; rom[16'h2210] = 0;
			for (k = 16'h1000; k < 16'h1900; k = k + 1) rom[k] = 8'(k * 29 + (k >> 5));
			rom[16'h3F00] = 8'h40; rom[16'h3FFA] = 0; rom[16'h3FFB] = 8'hFF; rom[16'h3FFC] = 0; rom[16'h3FFD] = 8'hC0; rom[16'h3FFE] = 0; rom[16'h3FFF] = 8'hFF;
		end
		for (k = 0; k < 32768; k = k + 1) begin c1.m[k] = {rom[2*k+1], rom[2*k]}; c2.m[k] = c1.m[k]; end
		repeat (20) @(posedge clk_sys); init = 0; repeat (2000) @(posedge clk_sys); #1 reset = 0;
		#21000000000; cmp = 1;                       // the console holds itself in reset for 20 ms
		$display("PROG=%0d DRV=%0d", PROG, DRV);
		stretch("running, 40 ms", 40000);
		#1 pause = 1; stretch("paused, 2 ms", 2000); #1 pause = 0;
		for (k = 0; k < 400; k = k + 1) begin repeat (37 + k) @(posedge clk_sys); #1 pause = ~pause; end pause = 0;
		stretch("running on, 60 ms", 60000);
		$display("  %0d reads, %0d of them met a refresh upstream does not make, %0d clocks with another byte than upstream's, %0d 6507 cycles, %0d outside the cartridge",
			reads, late, diff, p2, away);
		if (LN != 0) $display("  %0d calls, %0d lines for the ARM, %0d addresses changed in a quiet stretch", calls, lines, clash);
		if (LN != 0 && (calls < 100 || lines < 10000 || clash != 0)) bad = bad + 1;
		if (bad == 0 && late == 0 && diff == 0 && p2 > (LN != 0 ? 10000 : 90000) && away > (PROG == 2 ? 100 : LN != 0 ? 500 : 5000) && (PROG == 1) == !tia_en) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule
