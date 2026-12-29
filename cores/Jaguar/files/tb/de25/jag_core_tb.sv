// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/jag_core.sh: the whole emu of Jaguar.sv with a bench host in place of hps_io (below), on strict SDRAM chips.
// JAG_REF: upstream's text built for two SDRAM modules. Without: the DE25 build's text and its one chip. Both runs write
// what the console does, clock by clock from its reset's release, and its DRAM at the end; jag_core.sh compares them.
`timescale 1ps/1ps
module jag_core_tb;
reg clk50 = 0;
always #10000 clk50 = ~clk50;

wire [15:0] dq, al, ar;
wire [12:0] sa;
wire  [1:0] ba;
wire        ql, qh, ncs, nwe, nras, ncas, sck, cke;
`ifdef JAG_REF
`define HB 46     // upstream's HPS_BUS; the framework's has the link's taps above it
wire [`HB-1:0] hb;
wire [15:0] dq2;
wire [12:0] sa2;
wire  [1:0] ba2;
wire        ncs2, nwe2, nras2, ncas2, sck2;
jag_sdram_model #(.WLOG(16), .SEED(0)) chip2(.clk(sck2), .a(sa2), .ba(ba2), .ncs(ncs2), .nras(nras2), .ncas(ncas2), .nwe(nwe2),
	.dqml(sa2[11]), .dqmh(sa2[12]), .dq(dq2));
`else
`define HB 384
wire [`HB-1:0] hb;
`endif

emu emu(.CLK_50M(clk50), .RESET(1'b0), .HPS_BUS(hb), .SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_BA(ba), .SDRAM_DQML(ql), .SDRAM_DQMH(qh),
	.SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_CLK(sck), .SDRAM_CKE(cke),
`ifdef JAG_REF
	.SDRAM2_EN(1'b1), .SDRAM2_DQ(dq2), .SDRAM2_A(sa2), .SDRAM2_BA(ba2), .SDRAM2_nCS(ncs2), .SDRAM2_nWE(nwe2), .SDRAM2_nRAS(nras2),
	.SDRAM2_nCAS(ncas2), .SDRAM2_CLK(sck2),
`endif
	.AUDIO_L(al), .AUDIO_R(ar), .UART_RXD(1'b1), .USER_IN(7'h7F), .OSD_STATUS(1'b0), .HDMI_WIDTH(12'd1280), .HDMI_HEIGHT(12'd720));

`ifdef JAG_REF
jag_sdram_model #(.WLOG(16), .SEED(0)) chip(
`else
jag_sdram_model #(.WLOG(16), .SEED(0), .XRET(4800)) chip(
`endif
	.clk(sck), .a(sa), .ba(ba), .ncs(ncs), .nras(nras), .ncas(ncas), .nwe(nwe),
	.dqml(ql), .dqmh(qh), .dq(dq));

wire clk = emu.clk_sys;
wire [7:0] wbe = emu.ch1_be;
integer f, m, n = 2000000, cyc = 0, tref = -1, r, c, k, reads = 0, writes = 0, carts = 0, acts = 0, refs = 0, lit = 0, snd = 0, done = 0, cds = 0, tocs = 0;
integer gap [0:63];              // clocks from a console refresh to the console's next SDRAM or cartridge request
integer held = 0;                // DE25: clocks a console command waited in the controller
integer early = 0, lost = 0;     // DE25: early write requests unlike upstream's write; DRAM words the chip did not get
integer moved = 0;               // clocks on which the disc slot's LBA changed under an unanswered request
reg         lreq = 0;
reg  [31:0] llba = 0;
reg [1:0] eiq = 0;
// a write's data must be on the bus one clock before its strobe, and stay: the DE25's Butch takes it from a register
reg [63:0] wdq = 0; integer wbytes = 0, wlate = 0;
always @(posedge clk) begin
	wdq <= emu.jaguar_inst.dbus;
	for (integer i = 0; i < 8; i = i + 1) if (!emu.jaguar_inst.xwel[i]) begin
		wbytes = wbytes + 1; if (wdq[8*i +: 8] != emu.jaguar_inst.dbus[8*i +: 8]) wlate = wlate + 1;
	end
end
final $display("late data %0d of %0d", wlate, wbytes);
always @(posedge clk) begin
	lreq <= emu.cd_hps_req & ~emu.cd_hps_ack; llba <= emu.cd_hps_lba;
	if (lreq && emu.cd_hps_req && !emu.cd_hps_ack && llba != emu.cd_hps_lba) moved = moved + 1;
end
reg         on = 0, creq = 0;
reg   [9:0] row = 0;
reg  [31:0] snd_q = 0;
reg         go_q = 0;
reg         wv [0:2];
reg  [17:0] wa [0:2];
reg  [63:0] wd [0:2];
reg   [7:0] wm [0:2];
reg  [63:0] got;
reg  [15:0] w [0:3];
function [63:0] lanes(input [7:0] b); lanes = {{8{b[7]}}, {8{b[6]}}, {8{b[5]}}, {8{b[4]}}, {8{b[3]}}, {8{b[2]}}, {8{b[1]}}, {8{b[0]}}}; endfunction
wire        any = emu.ch1_act | emu.ch1_pch | emu.ch1_reqr | emu.ch1_reqw | emu.ch1_ref | emu.cart_ch2_req;
initial begin
	for (k = 0; k < 64; k = k + 1) gap[k] = 0;
	for (k = 0; k < 3; k = k + 1) wv[k] = 0;
	void'($value$plusargs("n=%d", n));
	f = $fopen("trace.txt", "w");
end
always @(posedge clk) begin
	if (emu.hps_io.sent && emu.jaguar_inst.xresetl && !on) begin on <= 1; $display("reset released at %0t ps", $time); end
	if (on) begin
		cyc <= cyc + 1;
		if (any && tref >= 0) begin gap[cyc - tref > 63 ? 63 : cyc - tref] = gap[cyc - tref > 63 ? 63 : cyc - tref] + 1; tref = -1; end
		if (emu.ch1_ref) begin tref = cyc; refs = refs + 1; $fwrite(f, "%0d F\n", cyc); end
		if (emu.ch1_act) begin acts = acts + 1; row = emu.dram_a; $fwrite(f, "%0d A %h\n", cyc, emu.dram_a); end
		if (emu.ch1_pch) $fwrite(f, "%0d P\n", cyc);
		if (emu.ch1_reqr) begin reads = reads + 1; $fwrite(f, "%0d R %h\n", cyc, emu.dram_addressp); end
		if (emu.ch1_reqw) begin
			writes = writes + 1; $fwrite(f, "%0d W %h %h %h\n", cyc, emu.dram_a, wbe, emu.dram_d);
			if (emu.dram_d[15:0] == 16'hF00D && row == 10'h3FF && done == 0) done = cyc;    // the program's last write
		end
		if (emu.cart_ch2_req) begin carts = carts + 1; $fwrite(f, "%0d C %h %b\n", cyc, emu.cart_ch2_addr, emu.cart_ch2_rnw); end
		if (emu.cd_hps_req && !creq) begin cds = cds + 1; $fwrite(f, "%0d D %h\n", cyc, emu.cd_hps_lba); end
		creq <= emu.cd_hps_req;
		if (emu.cd_toc_wr | emu.cd_toc_done) begin tocs = tocs + 1; $fwrite(f, "%0d T %h %h\n", cyc, emu.cd_toc_addr, emu.cd_toc_data); end
		eiq <= {emu.jaguar_inst.jerry_inst.dsp_inst.eints_n[0], emu.jaguar_inst.jerry_inst.jmisc_inst.ei1};
		if (eiq != {emu.jaguar_inst.jerry_inst.dsp_inst.eints_n[0], emu.jaguar_inst.jerry_inst.jmisc_inst.ei1}) $fwrite(f, "%0d I %b\n", cyc, eiq);
		if (emu.aud_rd_trig) $fwrite(f, "%0d Q %h %h\n", cyc, emu.audbus_out, emu.cd_stream_q);
		if (emu.vid_ce && {emu.vga_r, emu.vga_g, emu.vga_b} != 0) begin
			lit = lit + 1; $fwrite(f, "%0d V %h%h%h\n", cyc, emu.vga_r, emu.vga_g, emu.vga_b);
		end
		if ({al, ar} != snd_q) begin snd = snd + 1; snd_q <= {al, ar}; $fwrite(f, "%0d S %h %h\n", cyc, al, ar); end
`ifndef JAG_REF
		// the trace holds upstream's write; the controller's comes from dram_go_wr one clock earlier and must be the same
		go_q <= emu.dram_go_wr && emu.dram_be != 0;
		if (go_q != emu.ch1_reqw || (emu.ch1_reqw && (emu.sdram.wr_col != emu.dram_a[7:0] || emu.sdram.wr_be != wbe ||
				((emu.sdram.wr_din ^ emu.dram_d) & lanes(wbe)) != 0))) begin
			early = early + 1;
			if (early < 4) $display("early write at clock %0d: request %b, upstream's %b", cyc, go_q, emu.ch1_reqw);
		end
		// three clocks on, the four words are in the chip and no later write has begun
		if (wv[2]) begin
			for (k = 0; k < 4; k = k + 1) got[16*(k^1) +: 16] = chip.mem[{wa[2], 2'(k)}];
			if (((got ^ wd[2]) & lanes(wm[2])) != 0) begin
				lost = lost + 1;
				if (lost < 4) $display("lost write at clock %0d: row and column %h, bytes %h, %h, chip has %h", cyc, wa[2], wm[2], wd[2], got);
			end
		end
		for (k = 2; k > 0; k = k - 1) begin wv[k] <= wv[k-1]; wa[k] <= wa[k-1]; wd[k] <= wd[k-1]; wm[k] <= wm[k-1]; end
		wv[0] <= emu.ch1_reqw; wa[0] <= {row, emu.dram_a[7:0]}; wd[0] <= emu.dram_d; wm[0] <= wbe;
		if (emu.sdram.q_rd | emu.sdram.q_wr | emu.sdram.q_ref | emu.sdram.q_act | emu.sdram.q_pch) held = held + 1;
`endif
		if (cyc == n) begin
			$fclose(f);
			m = $fopen("mem.txt", "w");
			for (r = 0; r < 1024; r = r + 1) for (c = 0; c < 256; c = c + 1) begin
`ifdef JAG_REF
				for (k = 0; k < 2; k = k + 1) begin w[k] = chip.mem[(r << 10) + (c << 1) + k]; w[k + 2] = chip2.mem[(r << 10) + (c << 1) + k]; end
`else
				for (k = 0; k < 4; k = k + 1) w[k] = chip.mem[(r << 10) + (c << 2) + k];
`endif
				$fwrite(m, "%h%h%h%h\n", w[2], w[3], w[0], w[1]);
			end
			$fclose(m);
			$display("clocks %0d: DRAM reads %0d writes %0d rows %0d refreshes %0d, cartridge and BIOS words %0d, lit pixels %0d, audio changes %0d, CD sectors %0d, TOC words %0d, program done at %0d",
				cyc, reads, writes, acts, refs, carts, lit, snd, cds, tocs, done);
			$write("clocks from a refresh to the next request:"); for (k = 0; k < 64; k = k + 1) if (gap[k] > 0) $write(" %0d:%0d", k, gap[k]);
			$display("");
			chip.report("chip");
			$display("held %0d", held);
			$display("writes: early request unlike upstream's %0d, not in the chip %0d, of %0d", early, lost, writes);
			$display("moved %0d, disc mounts %0d", moved, emu.hps_io.mounts);
			$display("violations %0d", chip.bad(0));
			$display("END");
			$finish;
		end
	end
end
initial begin #60000000000; if (!on) begin $display("FAIL: the console never left reset"); $finish; end end
endmodule


// The host at hps_io's ports: the BIOS, then the cartridge, one word every GAP clocks (the mailbox's MISTER_OCRAM_FIO_GAP).
module hps_io #(parameter CONF_STR = "", CONF_STR_BRAM = 0, PS2DIV = 0, WIDE = 0, VDNUM = 1) (
	input  wire clk_sys, inout wire [`HB-1:0] HPS_BUS, output wire [1:0] buttons, output wire [127:0] status, input wire [15:0] status_menumask,
	input wire info_req, input wire [7:0] info, output wire forced_scandoubler, output wire [15:0] sdram_sz, input wire new_vmode,
	inout wire [21:0] gamma_bus,
	output wire [31:0] joystick_0, joystick_1, joystick_2, joystick_3, joystick_4,
	output wire [15:0] joystick_l_analog_0, joystick_l_analog_1, joystick_l_analog_2, joystick_l_analog_3, joystick_l_analog_4,
	output wire [15:0] joystick_r_analog_0, joystick_r_analog_1, joystick_r_analog_2, joystick_r_analog_3, joystick_r_analog_4,
	output reg ioctl_download, output reg [7:0] ioctl_index, output reg ioctl_wr, output reg [24:0] ioctl_addr, output reg [15:0] ioctl_dout,
	input wire ioctl_wait,
	input wire [31:0] sd_lba[VDNUM], input wire [5:0] sd_blk_cnt[VDNUM], input wire [VDNUM-1:0] sd_rd, sd_wr, output wire [VDNUM-1:0] sd_ack,
	output wire [7:0] sd_buff_addr, output wire [15:0] sd_buff_dout, input wire [15:0] sd_buff_din[VDNUM], output wire sd_buff_wr,
	output wire [VDNUM-1:0] img_mounted, output wire img_readonly, output wire [63:0] img_size,
	output wire [10:0] ps2_key, output wire [24:0] ps2_mouse, output wire [8:0] spinner_0, spinner_1);
assign buttons = 0, status = 0, forced_scandoubler = 0, sdram_sz = 0, gamma_bus[20:0] = 0, img_readonly = 1;
assign joystick_0 = 0, joystick_1 = 0, joystick_2 = 0, joystick_3 = 0, joystick_4 = 0, ps2_key = 0, ps2_mouse = 0, spinner_0 = 0, spinner_1 = 0;
assign joystick_l_analog_0 = 0, joystick_l_analog_1 = 0, joystick_l_analog_2 = 0, joystick_l_analog_3 = 0, joystick_l_analog_4 = 0;
assign joystick_r_analog_0 = 0, joystick_r_analog_1 = 0, joystick_r_analog_2 = 0, joystick_r_analog_3 = 0, joystick_r_analog_4 = 0;

// +cd: a made-up disc image in slot 1: 4 MB, a DiscJuggler 2 header with two tracks 40 sectors before its end.
// Request 20 gets no answer: the disc is mounted again instead, which also resets the console in play.
// +lane: the DE25 run gets its sectors through lw_blk_mux's mailbox side, on the HPS_BUS taps, not through sd_*.
reg         cd = 0, lane = 0, mnt = 0, ack = 0, bwr = 0;
reg   [7:0] ba = 0;
reg  [15:0] bd = 0;
integer     sectors = 0, mounts = 0, j;
assign img_mounted = {{(VDNUM-2){1'b0}}, mnt, 1'b0};
assign img_size = cd ? 64'd4194304 : 64'd0;
assign sd_buff_addr = ba, sd_buff_dout = bd;
wire cd_req, viaq;
wire [31:0] cd_lba;
`ifdef JAG_REF
assign cd_req = sd_rd[1], cd_lba = sd_lba[1], viaq = 1'b0;
`else
assign viaq = lane;
assign cd_req = lane ? HPS_BUS[134] : sd_rd[1], cd_lba = lane ? HPS_BUS[166:135] : sd_lba[1];
assign HPS_BUS[127:95] = {6'd0, ba, bd, bwr & lane, ack & lane, lane};
`endif
assign sd_ack = {{(VDNUM-2){1'b0}}, ack & ~viaq, 1'b0};
assign sd_buff_wr = bwr & ~viaq;
reg   [7:0] hdr [0:511];
integer     tk;
task le(input integer at, input [31:0] v); begin hdr[at] = v[7:0]; hdr[at+1] = v[15:8]; hdr[at+2] = v[23:16]; hdr[at+3] = v[31:24]; end endtask
initial begin
	for (tk = 0; tk < 512; tk = tk + 1) hdr[tk] = 0;
	hdr[0] = 1; hdr[2] = 2;                    // sessions, tracks
	for (tk = 0; tk < 2; tk = tk + 1) begin    // name's length, pregap, length, start, total, 2352-byte sectors
		hdr['h20 + 'h91 * tk] = 4; le('h3E + 'h91 * tk, 150); le('h42 + 'h91 * tk, 700 + 100 * tk);
		le('h5C + 'h91 * tk, 850 * tk); le('h60 + 'h91 * tk, 850 + 100 * tk); hdr['h74 + 'h91 * tk] = 2;
	end
end
function [15:0] cdw(input [31:0] lba, input integer j);
	if (lba == 32'd8152) cdw = {hdr[2*j+1], hdr[2*j]};
	else if (lba == 32'd8191 && j >= 252) cdw = j == 252 ? 16'h0004 : j == 253 ? 16'h8000 : j == 254 ? 16'hB000 : 16'h003F;
	else cdw = 16'(lba * 40503 + j * 771 + (lba >> 3));
endfunction
initial begin
	void'($value$plusargs("cd=%d", cd)); void'($value$plusargs("lane=%d", lane));
	#1; if (cd) begin
		wait (jag_core_tb.on); repeat (20000) @(posedge clk_sys);
		mnt <= 1; repeat (300) @(posedge clk_sys); mnt <= 0; mounts = 1;
		forever begin
			@(posedge clk_sys);
			if (cd_req) begin
				sectors = sectors + 1;
				repeat (400) @(posedge clk_sys);
				if (sectors == 20) begin mnt <= 1; repeat (300) @(posedge clk_sys); mnt <= 0; mounts = 2; end
				else begin
				ack <= 1; repeat (4) @(posedge clk_sys);
				for (j = 0; j < 256; j = j + 1) begin
					ba <= j; bd <= cdw(cd_lba, j); bwr <= 1; @(posedge clk_sys); bwr <= 0; repeat (3) @(posedge clk_sys);
				end
				ack <= 0;
				end
				repeat (4) @(posedge clk_sys);
			end
		end
	end
end

integer GAP = 6, i, waits = 0;
reg [15:0] bios [0:8191];
reg [15:0] cart [0:8191];
always @(posedge clk_sys) if (ioctl_wait && ioctl_download) waits <= waits + 1;
// as the mailbox: ioctl_wait is read GAP - 3 clocks after a word, so a wait that rises later would lose the next one
// PACE: a fixed number of clocks a word, longer than either controller needs, so that both consoles start on the same clock
integer PACE = 40, since = 0, clocks = 0;
always @(posedge clk_sys) begin since <= ioctl_wr ? 1 : since + 1; clocks <= clocks + 1; end
task word(input [15:0] v);
	begin
		ioctl_dout <= v; ioctl_wr <= 1; @(posedge clk_sys); ioctl_wr <= 0;
		repeat (GAP - 3) @(posedge clk_sys);
		while (ioctl_wait) @(posedge clk_sys);
		repeat (2) @(posedge clk_sys);
		while (since < PACE) @(posedge clk_sys);
		ioctl_addr <= ioctl_addr + 25'd2;
	end
endtask
task file(input [7:0] ix, input integer sel, input integer len);
	begin
		ioctl_index <= ix; ioctl_addr <= 0; repeat (10) @(posedge clk_sys); ioctl_download <= 1; repeat (10) @(posedge clk_sys);
		for (i = 0; i < len; i = i + 1) word(sel ? cart[i] : bios[i]);
		repeat (20) @(posedge clk_sys);
		while (sel && PACE != 0 && clocks[19:0] != 0) @(posedge clk_sys);     // both consoles leave reset on the same clock
		ioctl_download <= 0; repeat (10) @(posedge clk_sys);
	end
endtask
integer nb = 8192, nc = 8192, bad;
reg sent = 0;
initial begin
	void'($value$plusargs("gap=%d", GAP)); void'($value$plusargs("pace=%d", PACE));
	ioctl_download = 0; ioctl_wr = 0; ioctl_index = 0; ioctl_addr = 0; ioctl_dout = 0;
	$readmemh("bios.hex", bios); $readmemh("cart.hex", cart);
	#500000000;
	@(posedge clk_sys);
	file(8'd0, 0, nb);
	file(8'd1, 1, nc);
	sent = 1;
	$display("host: files sent, ioctl_wait high for %0d clocks", waits);
`ifndef JAG_REF
	bad = 0;
	for (i = 0; i < 8192; i = i + 1) begin
		if (jag_core_tb.chip.mem[(2 * 8192 + (i >> 9)) * 1024 + (i & 511)] != {cart[i][7:0], cart[i][15:8]}) bad = bad + 1;
		if (jag_core_tb.chip.mem[(3 * 8192 + 7168 + 896 + (i >> 9)) * 1024 + 512 + (i & 511)] != {bios[i][7:0], bios[i][15:8]}) bad = bad + 1;
	end
	$display("host: %0d words of 16384 wrong in the chip", bad);
`endif
end
endmodule
