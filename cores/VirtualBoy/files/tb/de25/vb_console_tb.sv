// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/vb_console.sh: the whole core (VirtualBoy.sv as the DE25 build has it, SYNTHESIS not defined) on the strict SDRAM
// chip. The host downloads vb_console_rom.py's ROM; the program must halt at its good end, and upstream's own check in
// VirtualBoy.sv ("cycle accepted without its SDRAM data") must stay silent. The two times it prints are the margin.
`timescale 1ps/1ps
module de25_pll_core(input wire refclk, input wire rst, output reg outclk_0 = 1, output reg outclk_1 = 1, output reg outclk_2 = 0,
	output reg locked = 0);
parameter PH = 8000;
localparam T = 12500;
initial forever begin
	#(T/2) outclk_1 = 0;
	#(T/2) begin outclk_1 = 1; outclk_0 = ~outclk_0; end
end
initial begin #(PH) outclk_2 = 1; forever #(T/2) outclk_2 = ~outclk_2; end
always @(posedge refclk) locked <= ~rst;
endmodule

module vb_console_tb;
parameter GOOD = 32'h0, BAD = 32'h0;
reg clk50 = 0;
always #10000 clk50 = ~clk50;
wire [383:0] hps_bus;
wire  [15:0] dq;
wire  [12:0] a;
wire   [1:0] ba;
wire         ck, cke, ql, qh, cs_n, cas_n, ras_n, we_n;
wire         dclk, drd, dwe;
reg          dbusy = 0, dready = 0;

emu emu(.CLK_50M(clk50), .PLL_REFCLK(clk50), .PLL_REFRST(1'b0), .RESET(1'b0), .HPS_BUS(hps_bus), .CLK_AUDIO(clk50),
	.HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .SD_MISO(1'b0), .SD_CD(1'b0), .OSD_STATUS(1'b0),
	.DDRAM_CLK(dclk), .DDRAM_BUSY(dbusy), .DDRAM_RD(drd), .DDRAM_WE(dwe), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(dready),
	.SDRAM_CLK(ck), .SDRAM_CKE(cke), .SDRAM_A(a), .SDRAM_BA(ba), .SDRAM_DQ(dq), .SDRAM_DQML(ql), .SDRAM_DQMH(qh),
	.SDRAM_nCS(cs_n), .SDRAM_nCAS(cas_n), .SDRAM_nRAS(ras_n), .SDRAM_nWE(we_n));
vb_sdram_model #(.WLOG(16)) chip(.clk(ck), .a(a), .ba(ba), .ncs(cs_n), .nras(ras_n), .ncas(cas_n), .nwe(we_n), .dqml(ql), .dqmh(qh), .dq(dq));

// the HPS DDR: busy for a while after each access, now and then for 3 us
integer s = 1, hold = 0, rdwait = 0, ddr_writes = 0;
always @(posedge dclk) begin
	dready <= rdwait == 1;
	if (rdwait > 0) rdwait <= rdwait - 1;
	if (!dbusy && (drd || dwe)) begin
		if (dwe) ddr_writes = ddr_writes + 1;
		if (drd) rdwait <= 40;
		hold = (({$random(s)} % 16) == 0) ? 120 : {$random(s)} % 12;
	end
	else if (hold > 0) hold = hold - 1;
	dbusy <= hold > 0;
end

// every cartridge cycle: when its data was there and when the CPU took it, in clk_sys clocks after the address
wire    cyc = emu.cart_cycle_w;
integer age = 0, ready_at = 0, rom_n = 0, rd_n = 0, wr_n = 0, max_ready = 0, min_taken = 1000, min_spare = 1000, waits = 0, refs = 0;
reg     tag_q = 0, act = 0, seen = 0, rom_q = 0, wr_q = 0, win_q = 0;
always @(posedge emu.clk_sys) begin
	if (emu.pll_locked && !emu.core_reset) begin
		if (act && (!cyc || emu.ext_cycle_tag != tag_q)) begin
			if (rom_q) rom_n = rom_n + 1; else if (wr_q) wr_n = wr_n + 1; else rd_n = rd_n + 1;
			if (!wr_q && ready_at > max_ready) max_ready = ready_at;
			if (!wr_q && age < min_taken) min_taken = age;
			if (!wr_q && age - ready_at < min_spare) min_spare = age - ready_at;
			act = 0;
		end
		if (cyc && !act) begin act = 1; age = 0; seen = 0; ready_at = 99; end
		if (act) begin
			age = age + 1;
			if (emu.cart_cycle_ok_w && !seen) begin seen = 1; ready_at = age; end
		end
		tag_q = emu.ext_cycle_tag; rom_q = emu.rom_core_req_w; wr_q = emu.p1_cpu_write_req_w;
		if (emu.cpu_shadow_hold_q) waits = waits + 1;
		if (emu.cart_refresh_window_w && !win_q) refs = refs + 1;
		win_q = emu.cart_refresh_window_w;
	end
end

integer viol;
initial begin
	wait (emu.rom_loaded && !emu.core_reset);
	$display("%0t: the ROM is loaded and the console starts, %0d fill and clear writes in DDR", $time, ddr_writes);
	wait (emu.u_virtualboy.cpu_halted_o);
	#1000000;
	chip.report("DE25");
	viol = chip.v_setup + chip.v_hold + chip.v_trcd + chip.v_trp + chip.v_trp_ref + chip.v_trc + chip.v_trfc + chip.v_trrd +
		chip.v_noact + chip.v_actopen + chip.v_refopen + chip.v_dqclash;
	$display("cartridge cycles: %0d ROM, %0d RAM reads, %0d RAM writes, %0d refresh windows; read data valid %0d ns after the address at the latest, taken at %0d ns at the earliest, in one cycle never less than %0d clocks after it was valid; %0d clocks held for the DDR queue",
		rom_n, rd_n, wr_n, refs, max_ready * 25, min_taken * 25, min_spare, waits);
	$display("%0s: halted at %h (good end %h), %0d chip violations", (emu.u_virtualboy.dbg_pc_o >= GOOD && emu.u_virtualboy.dbg_pc_o < GOOD + 16 &&
		viol == 0 && rom_n > 1000 && rd_n > 100 && wr_n > 100 && refs > 20 && min_spare >= 0) ? "PASS" : "FAIL", emu.u_virtualboy.dbg_pc_o, GOOD, viol);
	$finish;
end
initial begin #(64'd150000000000); $display("FAIL: timeout at pc %h, loaded %b", emu.u_virtualboy.dbg_pc_o, emu.rom_loaded); $finish; end
endmodule
