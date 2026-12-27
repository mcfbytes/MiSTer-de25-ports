// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv and the memory parts of Ti994a.sv itself on a strict chip at pin level: tb/de25/ti994a_sdram.sh cuts
// those parts out of the source (glue_*.svh). Downloads through a model of the OCRAM lane, a CPU that takes its word at
// its fixed clock, refresh in the way or not, the NVRAM file loaded and saved over a model of the serial link, the erase.
`timescale 1ps/1ps
module ti994a_sdram_tb;
parameter integer T = 23280, P = 19400;              // clk_sys period; SDRAM clock phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk_sys's; pin to register
parameter integer GAP = 5, N = 6000, NDL = 6000, SEED = 1, T_AC = 6000;
parameter integer STB = 20;                          // clocks between two bytes on the serial link
parameter integer TAKE = 35;                         // the CPU's clock: do_read3 in tms9900.vhd, counted from its rd

reg clk = 0; always #(T/2) clk = ~clk;
reg sdclk = 0; always @(clk) sdclk <= #(P + DC) clk;
integer seed = SEED, bad = 0;
function integer rnd(input integer n); rnd = $unsigned($random(seed)) % n; endfunction

// ---- what Ti994a.sv's parts use and the script does not cut out
`include "glue_decl.svh"
assign clk_sys = clk;
wire         clk_sdram = 1'b0;                       // the pin's clock is sdclk above
reg          pll_locked = 0;
reg   [63:0] st = 0; assign status = st;
reg   [63:0] status_o; reg status_update;
reg          dl = 0, iow = 0;
assign ioctl_download = dl; assign ioctl_wr = iow;
reg    [7:0] ioctl_index = 2, ioctl_dout = 0;
reg   [26:0] ioctl_addr = '1;
wire  [31:0] sd_lba[4];
wire   [3:0] sd_rd, sd_wr;
reg    [3:0] sd_ack = 0, img_mounted = 0;
reg   [31:0] img_size = 4096;
reg   [13:0] sd_addr = 0;
wire   [8:0] sd_buff_addr = sd_addr[8:0];
reg    [7:0] sd_buff_dout = 0;
wire   [7:0] sd_buff_din[4];
reg          sd_buff_wr = 0;
assign sd_rd[3] = nv_rd; assign sd_wr[3] = nv_wr; assign sd_lba[3] = nv_lba; assign sd_buff_din[3] = nv_din;
reg          frq = 0;                                // a floppy asks for a block
assign sd_rd[2:0] = {2'b00, frq}; assign sd_wr[2:0] = 0;
wire  [15:0] SDRAM_DQ; wire [12:0] SDRAM_A; wire [1:0] SDRAM_BA;
wire         SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS;
`include "glue_mem.svh"
`include "glue_nv.svh"

// ---- the console's side: the registers of ep994a.vhd between the CPU and the controller
reg   [24:0] cpu_a = 0, ram_ar = 0; reg [15:0] cpu_d = 0; reg cpu_rd = 0, cpu_wr = 0, ce_n = 1, we_n = 1, holda = 0, cpu_idle = 1;
always @(posedge clk) begin
	ram_ar <= cpu_a; ce_n <= ~(cpu_rd | cpu_wr); we_n <= ~cpu_wr;
	holda <= pause & cpu_idle;
end
assign ram_a = ram_ar; assign ram_ce_n = ce_n; assign ram_we_n = we_n; assign ram_be_n = 2'b00; assign ram_do = cpu_d;
assign cpu_paused = holda & pause;
assign vram_a = 0; assign vram_we = 0; assign vram_do = 0; assign speech_a = 0;

// ---- the pins, delayed to and from the chip
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(SDRAM_A, SDRAM_BA, SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS, SDRAM_DQMH, SDRAM_DQML) begin
	A_p <= #(DO) SDRAM_A; BA_p <= #(DO) SDRAM_BA; DQM_p <= #(DO) {SDRAM_DQMH, SDRAM_DQML};
	{nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS};
end
always @(sdram.dq_oe, sdram.dq_o) begin oe_p <= #(DO) sdram.dq_oe; o_p <= #(DO) sdram.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
// 8192 rows in 64 ms is 7.8 us on average; one interval may stretch by an access
ti994a_sdram_model #(.T_AC(T_AC), .REF_GAP(8600000)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p),
	.we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign SDRAM_DQ = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;
function [7:0] cell_(input [24:0] a);                 // the chip's byte at a byte address
	reg [15:0] w;
	begin w = chip.mem[{a[24:23], a[13:1], a[22:14]}]; cell_ = a[0] ? w[15:8] : w[7:0]; end
endfunction

// ---- the lane: a strobe every GAP + 2 clocks, held while Ti994a.sv's ioctl_wait is high
`include "glue_wait.svh"
function [7:0] rom(input [24:0] a); rom = a[7:0] * 8'd7 + a[15:8] * 8'd13 + a[19:16] * 8'd29 + 8'h5a; endfunction
localparam [1:0] L_IDLE = 0, L_STB = 1, L_ACK = 2, L_NEXT = 3;
reg   [1:0] ps = L_IDLE;
reg   [2:0] cnt = 0;
reg         go = 0, strobe = 0, wr = 0;
reg   [7:0] lane_d = 0;
integer     sent = 0;
always @(posedge clk) begin
	case (ps)
		L_IDLE: begin strobe <= 0; cnt <= 0; if (go && sent < NDL) ps <= L_ACK; end   // the frame's command word goes first: its ack waits too
		L_STB:  begin strobe <= 1; cnt <= 0; lane_d <= rom(sent); sent <= sent + 1; ps <= L_ACK; end
		L_ACK:  begin strobe <= 0; if (lwait) cnt <= 0; else if (cnt == GAP - 1) ps <= L_NEXT; else cnt <= cnt + 1'd1; end
		L_NEXT: ps <= sent < NDL ? L_STB : L_IDLE;
	endcase
	wr <= strobe;
	if (strobe) begin ioctl_addr <= ioctl_addr + 1'd1; ioctl_dout <= lane_d; end
	iow <= wr;
end

// ---- the CPU: rd or wr with the address, 35 clocks later the word; the next access may follow after one clock
integer k, nrd = 0;
task automatic rdw(input [24:0] a, input [15:0] want, input integer low); begin
	@(posedge clk); #1 cpu_a = a; cpu_rd = 1; cpu_idle = 0;
	repeat (TAKE) @(posedge clk);
	nrd = nrd + 1;
	if (ram_di !== want) begin
		bad = bad + 1; if (bad < 8) $display("READ %h: %h, wanted %h, %0t ps", {a, 1'b0}, ram_di, want, $time);
	end
	#1 cpu_rd = 0;
	if (low > 1) begin repeat (low - 1) @(posedge clk); #1 cpu_idle = 1; end
end endtask
task automatic wrw(input [24:0] a, input [15:0] d, input integer low); begin
	@(posedge clk); #1 cpu_a = a; cpu_d = d; cpu_wr = 1; cpu_idle = 0;
	repeat (TAKE) @(posedge clk);
	#1 cpu_wr = 0;
	if (low > 1) begin repeat (low - 1) @(posedge clk); #1 cpu_idle = 1; end
end endtask

// ---- the host's side of the NVRAM file (hps_io: the word strobes, sd_buff_addr, sd_ack)
reg [7:0] file_ [0:4095], got [0:4095];
// a floppy on slot 0 as fdc1772 behaves: its request falls with its ack, and it is done only when its ack falls
reg fbusy = 0, fackD = 0;
integer nfl = 0;
always @(posedge clk) begin
	fackD <= fd_ack[0];
	if (fd_ack[0]) frq <= 0;
	if (fackD & ~fd_ack[0]) fbusy <= 0;
end
task fl_ask; begin @(posedge clk); #1 frq = 1; fbusy = 1; end endtask
task automatic fl_serve(input integer from); integer i; begin
	for (i = from; i < 256; i = i + 1) begin             // its bytes must not reach the SDRAM
		#1 sd_buff_dout = ~i;
		@(posedge clk); #1 sd_buff_wr = 1;
		@(posedge clk); #1 sd_buff_wr = 0;
		@(posedge clk); #1 sd_addr = sd_addr + 1'd1;
		repeat (STB - 3) @(posedge clk);
	end
	#1 sd_ack[0] = 0;
	repeat (6) @(posedge clk);
	if (fbusy) begin bad = bad + 1; $display("NVRAM: the floppy never saw its ack fall"); end
	nfl = nfl + 1;
	repeat (300) @(posedge clk);                         // the host's next command
end endtask
integer pausing = 0;
always @(posedge clk) begin
	pausing <= pause ? pausing + 1 : 0;
	if (pausing > 400000) begin $display("FAIL: the NVRAM transfer never ends"); $finish; end
end
task automatic block(input save); integer b, i; begin
	wait (save ? sd_wr[3] : sd_rd[3]);
	b = sd_lba[3];
	if (b == 9) begin fl_ask; repeat (40) @(posedge clk); #1 sd_ack[0] = 1; sd_addr = 0; fl_serve(0); end   // both ask at once
	repeat (rnd(2000) + 40) @(posedge clk);           // the host takes its time: an idle controller refreshes by itself
	#1 sd_ack[3] = 1; sd_addr = 0;
	repeat (STB) @(posedge clk);
	if (!save) wait (sdram.refresh_count == 330 + b); // the first byte of some blocks meets a refresh
	for (i = 0; i < 256; i = i + 1) begin
		if (b == 5 && i == 100) begin #1 frq = 1; fbusy = 1; end   // the floppy asks in the middle of a block
		if (save) begin
			#1 got[b * 256 + i] = sd_buff_din[3]; sd_addr = sd_addr + 1'd1;
			repeat (STB) @(posedge clk);
		end else begin
			#1 sd_buff_dout = file_[b * 256 + i];
			@(posedge clk); #1 sd_buff_wr = 1;
			@(posedge clk); #1 sd_buff_wr = 0;
			@(posedge clk); #1 sd_addr = sd_addr + 1'd1;
			repeat (STB - 3) @(posedge clk);
		end
	end
	#1 sd_ack[3] = 0;
	if (b == 5) begin repeat (300) @(posedge clk); #1 sd_ack[0] = 1; sd_addr = 0; fl_serve(0); end
end endtask

integer i, j, w0, nerase;
reg [15:0] sh [0:2047];                               // shadow of the CPU's RAM words
reg [24:0] pc;
initial begin
	#(T * 20 + 3) pll_locked = 1;
	// a cartridge; the first bytes wait for the start-up
	dl = 1; go = 1;
	wait (sent == NDL); repeat (60) @(posedge clk);
	#1 w0 = chip.writes; dl = 0; go = 0;
	w0 = w0 - 256;                                     // the last words of the clearing (ti994a_sdram.sh)
	if (w0 != NDL) begin bad = bad + 1; $display("the download wrote %0d bytes of %0d", w0, NDL); end
	repeat (300) @(posedge clk);
	for (i = 0; i < NDL / 2; i = i + 1) rdw(i, {rom(2 * i), rom(2 * i + 1)}, 1);
	// RAM in the SAMS area, then a mix with idle gaps, hits on the held word and writes to the word just read
	for (i = 0; i < 2048; i = i + 1) begin sh[i] = $random(seed); wrw(25'h80000 + i, sh[i], 1 + rnd(3)); end
	pc = 0;
	for (i = 0; i < N; i = i + 1) begin
		j = rnd(2048);
		case (rnd(8))
			0, 1: begin sh[j] = $random(seed); wrw(25'h80000 + j, sh[j], 1 + rnd(4)); end
			2:    begin rdw(25'h80000 + j, sh[j], 1); sh[j] = ~sh[j]; wrw(25'h80000 + j, sh[j], 1); rdw(25'h80000 + j, sh[j], 1); end
			3:    begin rdw(25'h80000 + j, sh[j], 1); rdw(25'h80000 + j, sh[j], 1 + rnd(4)); end
			default: begin pc = (pc + 1) % (NDL / 2); rdw(pc, {rom(2 * pc), rom(2 * pc + 1)}, 1 + rnd(4)); end
		endcase
		if (rnd(32) == 0) repeat (rnd(3000)) @(posedge clk);
	end
	// the NVRAM file into 1000-1fff while the CPU is inside an instruction, and back
	for (i = 0; i < 4096; i = i + 1) file_[i] = $random(seed);
	fork
		begin wait (sd_ack[0]); @(posedge clk); #1 st[60] = 1; repeat (200) @(posedge clk); #1 st[60] = 0; end   // a floppy block is under way
		begin for (k = 0; k < 6; k = k + 1) rdw(25'h80000 + k, sh[k], 1); rdw(25'h80006, sh[6], 5); end
		begin fl_ask; repeat (10) @(posedge clk); #1 sd_ack[0] = 1; sd_addr = 0; fl_serve(0); for (j = 0; j < 16; j = j + 1) block(0); end
	join
	wait (!pause); repeat (20) @(posedge clk);
	for (i = 0; i < 4096; i = i + 1) if (cell_(25'h1000 + i) !== file_[i]) begin
		bad = bad + 1; if (bad < 8) $display("NVRAM load: byte %0d is %h, wanted %h", i, cell_(25'h1000 + i), file_[i]);
	end
	for (i = 0; i < 2048; i = i + 1) rdw(25'h800 + i, {file_[2 * i + 1], file_[2 * i]}, 1);
	for (i = 0; i < 2048; i = i + 1) begin file_[2 * i] = $random(seed); file_[2 * i + 1] = $random(seed); wrw(25'h800 + i, {file_[2 * i + 1], file_[2 * i]}, 1); end
	fork
		begin @(posedge clk); #1 st[61] = 1; repeat (200) @(posedge clk); #1 st[61] = 0; end
		begin for (i = 0; i < 6; i = i + 1) rdw(25'h80000 + i, sh[i], 1); rdw(25'h80006, sh[6], 5); end
		for (j = 0; j < 16; j = j + 1) block(1);
	join
	wait (!pause); repeat (20) @(posedge clk);
	for (i = 0; i < 4096; i = i + 1) if (got[i] !== file_[i]) begin
		bad = bad + 1; if (bad < 8) $display("NVRAM save: byte %0d is %h, wanted %h", i, got[i], file_[i]);
	end
	// Reset & Detach: the ends of the three areas only
	w0 = chip.writes;
	@(posedge clk); #1 st[27] = 1; repeat (20) @(posedge clk); #1 st[27] = 0;
	repeat (40) @(posedge clk);
	wait (!erase_wr && sdram_ready); @(posedge clk); #1 erase_addr = 27'h7ff00;
	wait (erase_addr == 27'h86100); wait (!erase_wr && sdram_ready); @(posedge clk); #1 erase_addr = 27'h9ff00;
	wait (!erasing); repeat (40) @(posedge clk);
	for (i = 'h7ff08; i < 'h7ffff; i = i + 1) if (cell_(i) !== 0) bad = bad + 1;
	for (i = 'h86008; i < 'h860f8; i = i + 1) if (cell_(i) !== 0) bad = bad + 1;
	for (i = 'h9ff08; i < 'h9ffff; i = i + 1) if (cell_(i) !== 0) bad = bad + 1;
	for (i = 'hfd008; i < 'hfdfff; i = i + 1) if (cell_(i) !== 0) bad = bad + 1;
	nerase = chip.writes - w0;
	if (nerase < 4000) begin bad = bad + 1; $display("the erase wrote %0d bytes", nerase); end
	if (nfl != 5) begin bad = bad + 1; $display("%0d floppy blocks, wanted 5", nfl); end
	if (bad == 0 && chip.errors == 0 && clash == 0 && nrd > NDL / 2 + N / 2)
		$display("PASS P %0d DC %0d DI %0d GAP %0d STB %0d: %0d reads, NVRAM both ways, %0d bytes erased, longest refresh gap %0d ns",
			P, DC, DI, GAP, STB, nrd, nerase, chip.worst / 1000);
	else $display("FAIL P %0d DC %0d DI %0d GAP %0d STB %0d: %0d bad, chip %0d, clash %0d, reads %0d",
		P, DC, DI, GAP, STB, bad, chip.errors, clash, nrd);
	$finish;
end
initial begin #(64'd23280 * 6000000); $display("FAIL: no end after 6 million clocks"); $finish; end
endmodule

module de25_sdram_clk(input wire clk, output wire SDRAM_CLK); assign SDRAM_CLK = clk; endmodule
module spram #(parameter addr_width = 8, data_width = 8)
	(input wire clock, input wire [addr_width-1:0] address, input wire [data_width-1:0] data, input wire wren, output reg [data_width-1:0] q);
reg [data_width-1:0] mem [0:(1<<addr_width)-1];
always @(posedge clock) if (wren) mem[address] <= data; else q <= mem[address];
endmodule
