// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/vb_cart.sh: rtl/Mem/vb_cart_rom.sv and what is below it, with the DE25 controller and a strict chip model.
// 1: a ROM download at the mailbox player's pace while the cartridge RAM is being filled; every word must arrive, and
//    the download must move on during the fill. STEADY=1 keeps the fill at its usual pace, with no pause to slip through.
// 2: CPU cycles as the console makes them: a read's data must be there when the CPU takes it, 125 ns after the address,
//    with no READY to wait for, also beside the console's refresh windows. Cartridge RAM is written and read back.
`timescale 1ps/1ps
module vb_cart_tb;
parameter PH    = 8000;
parameter GAP   = 5;          // MISTER_OCRAM_FIO_GAP
parameter WORDS = 8192;
parameter FILL  = 16384;
parameter READS = 40000;
parameter SEED  = 1;
parameter STEADY = 0;
parameter MOVED = 1000;       // words to be acknowledged before the fill ends
localparam T = 12500;

reg clk_ram = 1, clk_sys = 1, clk_ph = 0;
always #(T/2) clk_ram = ~clk_ram;
always #(T) clk_sys = ~clk_sys;
initial begin #(PH); clk_ph = 1; forever #(T/2) clk_ph = ~clk_ph; end

integer s = SEED, bad = 0;
reg         reset = 1, download = 0, wr = 0, stopped = 1, window = 0;
reg  [26:0] waddr = 0;
reg  [15:0] wdata = 0;
wire        iowait, loaded, bg_ready, bg_done, fg_idle, quiet, resp_ready, sram_valid, sram_done;
wire [15:0] rom_q, sram_q, bg_q;
reg         rom_req = 0, sram_req = 0, sram_we = 0, tag = 0, bg_req = 0;
reg  [23:0] rom_addr = 0;
reg  [25:0] sram_addr = 0, bg_addr = 0;
reg  [15:0] sram_d = 0;

wire [15:0] dq;
wire [12:0] a;
wire  [1:0] ba;
wire        ql, qh, cs_n, we_n, ras_n, cas_n, cke, ck;

function [15:0] romword(input integer i); romword = (i * 16'h9E37) ^ (i >> 3) ^ 16'h5A5A; endfunction

vb_cart_rom dut(.clk_sys(clk_sys), .clk_ram(clk_ram), .clk_ram_pin(clk_ph), .reset_i(reset),
	.rom_download_i(download), .ioctl_wr_i(wr), .ioctl_addr_i(waddr), .ioctl_dout_i(wdata), .ioctl_wait_o(iowait), .rom_loaded_o(loaded),
	.req_valid_i(rom_req), .req_tag_i(tag), .req_addr_i(rom_addr), .resp_data_o(rom_q), .resp_ready_o(resp_ready),
	.sram_req_i(sram_req), .sram_we_i(sram_we), .sram_addr_i(sram_addr), .sram_write_data_i(sram_d), .sram_be_i(2'b01),
	.sram_read_lane_i(1'b0), .sram_tag_i(tag), .sram_read_data_o(sram_q), .sram_read_valid_o(sram_valid), .sram_access_done_o(sram_done),
	.sram_bg_req_i(bg_req), .sram_bg_we_i(1'b1), .sram_bg_addr_i(bg_addr), .sram_bg_write_data_i(16'hFFFF), .sram_bg_be_i(2'b11),
	.sram_bg_ready_o(bg_ready), .sram_bg_done_o(bg_done), .sram_bg_read_data_o(bg_q), .foreground_idle_o(fg_idle),
	.refresh_window_i(window), .cpu_stopped_i(stopped), .quiet_o(quiet),
	.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(ql), .SDRAM_DQMH(qh), .SDRAM_BA(ba), .SDRAM_nCS(cs_n), .SDRAM_nWE(we_n), .SDRAM_nRAS(ras_n),
	.SDRAM_nCAS(cas_n), .SDRAM_CKE(cke), .SDRAM_CLK(ck));
vb_sdram_model #(.WLOG(16)) chip(.clk(ck), .a(a), .ba(ba), .ncs(cs_n), .nras(ras_n), .ncas(cas_n), .nwe(we_n), .dqml(ql), .dqmh(qh), .dq(dq));

// the fill, as VirtualBoy.sv's P1_SOURCE_INIT: a level until the write is done, a clock or two low, the next one; now
// and then longer, as when the save mirror's DDR write is slow
integer filled = 0, rest = 0;
reg     fill = 0;
always @(posedge clk_sys) begin
	if (bg_req && bg_done) begin bg_req <= 0; filled = filled + 1; rest = (!STEADY && ({$random(s)} % 8) == 0) ? {$random(s)} % 14 : 1; end
	else if (rest > 0) rest = rest - 1;
	else if (!bg_req && fill && filled < FILL) begin bg_req <= 1; bg_addr <= {2'b01, 24'd0} + 2 * filled; end
end

// the download player (sys/lw_lane.sv, lw_link_seq): a word is acknowledged after GAP clocks in a row without
// ioctl_wait; the next strobe comes 2 clocks later or whenever its word arrives, whatever ioctl_wait then is
integer sent = 0, low = 0, pause = 0, during = 0;
reg     acked = 1;
always @(posedge clk_sys) begin
	wr <= 0;
	if (!acked) begin
		low = iowait ? 0 : low + 1;
		if (low == GAP) begin acked = 1; if (filled < FILL) during = during + 1; pause = (({$random(s)} % 8) == 0) ? {$random(s)} % 40 : 1; end
	end
	else if (pause > 0) pause = pause - 1;
	else if (download && sent < WORDS) begin
		wr <= 1; waddr <= 2 * sent; wdata <= romword(sent); sent = sent + 1; acked = 0; low = -1;
	end
end

// refresh pulses the controller gets, and how many it still owes: none may be lost under the console's own traffic
integer pulses = 0, ram_clocks = 0, unpaid;
reg     ref_old = 0;
always @(posedge clk_ram) begin
	ref_old <= dut.u_sdram.u_core.refresh;
	if (!dut.u_sdram.u_core.init_done) pulses = dut.u_sdram.u_core.refresh_debt_q;
	else begin ram_clocks = ram_clocks + 1; if (dut.u_sdram.u_core.refresh && !ref_old) pulses = pulses + 1; end
end

reg  [7:0] shadow [0:1023];
integer    i, k, n, lost = 0, late = 0, cyc = 0, wstart = -1000;
reg [15:0] want;
always @(posedge clk_sys) begin
	cyc <= cyc + 1;
	if (cyc - wstart == 16) window <= 0;    // refresh_busy_o: 8 CPU clocks
end

task cycle(input integer kind, input integer ix);   // 0 ROM read, 1 RAM read, 2 RAM write; starts and ends on clk_sys
	begin
		tag <= ~tag;
		rom_req <= kind == 0; sram_req <= kind != 0; sram_we <= kind == 2;
		if (kind == 0) rom_addr <= 2 * ix; else sram_addr <= {2'b01, 24'd0} + 2 * ix;
		if (kind == 2) begin sram_d <= {8'd0, ix[7:0] ^ n[7:0]}; shadow[ix] = ix[7:0] ^ n[7:0]; end
		repeat (5) @(posedge clk_sys);      // the CPU takes the data at this edge, a cycle begun in the pause 500 ns
		while (cyc - wstart < 20) @(posedge clk_sys);   // after the pause began (rtl/vue.v, refresh_block_w)
		want = (kind == 0) ? romword(ix) : {8'hFF, shadow[ix]};
		if (kind != 2 && (kind == 0 ? rom_q : sram_q) !== want) begin
			late = late + 1;
			if (late < 5) $display("%0t: kind %0d word %h read as %h, %h expected", $time, kind, ix, kind == 0 ? rom_q : sram_q, want);
		end
		if (kind == 2 && !sram_done) begin late = late + 1; if (late < 5) $display("%0t: a write was not taken", $time); end
	end
endtask

initial begin
	for (i = 0; i < 1024; i = i + 1) shadow[i] = 8'hFF;
	repeat (20) @(posedge clk_sys); reset <= 0;
	#(300 * 64'd1000000); @(posedge clk_sys);
	pause = 6; download <= 1; fill <= 1;   // the first word comes some clocks after the download's start
	wait (sent == WORDS && acked); repeat (4) @(posedge clk_sys);
	wait (!iowait); @(posedge clk_sys); download <= 0;
	wait (loaded && filled == FILL); repeat (100) @(posedge clk_sys);
	for (i = 0; i < WORDS; i = i + 1) if (chip.peek(2'd0, i >> 10, i[9:0]) !== romword(i)) lost = lost + 1;
	$display("download: %0d words sent, %0d lost, %0d fill writes, %0d words during the fill", sent, lost, filled, during);
	if (during < MOVED) begin bad = bad + 1; $display("the download stood still during the fill"); end
	stopped <= 0; repeat (20) @(posedge clk_sys);
	for (n = 0; n < READS; n = n + 1) begin
		// every 16 us the console pauses the bus for 400 ns; a cycle may start anywhere in the pause
		if (cyc - wstart >= 640) begin
			rom_req <= 0; sram_req <= 0; window <= 1; wstart = cyc;
			repeat (1 + ({$random(s)} % 18)) @(posedge clk_sys);
		end
		k = {$random(s)} % 8;
		cycle(k < 5 ? 0 : k < 7 ? 1 : 2, k < 5 ? {$random(s)} % WORDS : {$random(s)} % 1024);
		if (k[0]) begin rom_req <= 0; sram_req <= 0; repeat ({$random(s)} % 4) @(posedge clk_sys); end
	end
	rom_req <= 0; sram_req <= 0; repeat (40) @(posedge clk_sys);
	chip.report("DE25");
	unpaid = pulses - (chip.n_ref - 8);
	$display("refreshes: %0d of %0d pulses, in %0d clocks, the chip needs %0d", chip.n_ref - 8, pulses, ram_clocks, ram_clocks / 625);
	if (unpaid != 0 || pulses * 625 < ram_clocks) begin bad = bad + 1; $display("refreshes were lost"); end
	bad = bad + lost + late + chip.v_setup + chip.v_hold + chip.v_trcd + chip.v_trp + chip.v_trp_ref + chip.v_trc + chip.v_trfc + chip.v_trrd +
		chip.v_noact + chip.v_actopen + chip.v_refopen + chip.v_dqclash;
	$display("%0s: %0d words lost, %0d of %0d cycles without their data, %0d faults in all", bad == 0 ? "PASS" : "FAIL", lost, late, READS, bad);
	$finish;
end
initial begin #(64'd60000000000); $display("FAIL: timeout, %0d sent, %0d filled", sent, filled); $finish; end
endmodule
