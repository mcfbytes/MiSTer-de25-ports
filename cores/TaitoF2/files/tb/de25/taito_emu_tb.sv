// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/taitof2_emu.sh: the game module (rtl/F2.sv and all it holds) under a small 68000 program, with SDRAM and DDR
// models. Built once as this board's text and once as the DE10's; both print hashes, which must be equal.
`timescale 1ns/1ps
import system_consts::*;
module taito_emu_tb;
reg clk = 0; always #9 clk = ~clk;
reg reset = 1;
integer cyc = 0, clocks;
reg [15:0] rom [0:4095];

wire ce_pixel, hsync, hblank, vsync, vblank; wire [7:0] r, g, b; wire [15:0] audio;
wire [26:0] ca, s0a, sma, aa; wire cr, s0r, smr, ar;
reg ck = 0, s0k = 0, smk = 0, ak = 0;
reg [63:0] cq = 0, smq = 0; reg [31:0] s0q = 0; reg [15:0] aq = 0;
ddr_if ddr();

F2 dut(.clk(clk), .reset(reset), .game(GAME_FINALB), .ce_pixel(ce_pixel), .hsync(hsync), .hblank(hblank), .vsync(vsync), .vblank(vblank),
	.red(r), .green(g), .blue(b), .joystick_p1(10'd0), .joystick_p2(10'd0), .joystick_p3(10'd0), .joystick_p4(10'd0), .start(4'd0), .coin(4'd0),
	.analog_inc(1'b0), .analog_abs(1'b0), .analog_p1(8'd0), .analog_p2(8'd0), .dswa(8'hff), .dswb(8'hff),
	.sdr_cpu_addr(ca), .sdr_cpu_q(cq), .sdr_cpu_req(cr), .sdr_cpu_ack(ck), .sdr_scn0_addr(s0a), .sdr_scn0_q(s0q), .sdr_scn0_req(s0r), .sdr_scn0_ack(s0k),
	.sdr_scn_mux_addr(sma), .sdr_scn_mux_q(smq), .sdr_scn_mux_req(smr), .sdr_scn_mux_ack(smk), .sdr_audio_addr(aa), .sdr_audio_q(aq),
	.sdr_audio_req(ar), .sdr_audio_ack(ak), .ddr(ddr), .obj_debug_idx(13'h1fff), .audio_out(audio), .audio_filter_en(2'b11),
	.ss_do_save(1'b0), .ss_do_restore(1'b0), .ss_index(2'd0), .ss_state_out(), .bram_addr(24'd0), .bram_data(8'd0), .bram_wr(1'b0),
	.sync_fix(1'b1), .pause(1'b0));

function [15:0] mix(input [31:0] x); mix = x[15:0] ^ x[31:16] ^ (x[15:0] * 16'h9e37); endfunction
function [15:0] word(input [26:0] a); word = (a < 27'h2000) ? rom[a[12:1]] : mix({5'd0, a[26:1], 1'b0}); endfunction

// SDRAM: each channel answers six clocks after its request toggles
integer cc = 0, c0 = 0, cm = 0, cu = 0;
always @(posedge clk) begin
	if (cr !== ck) begin cc = cc + 1; if (cc == 6) begin cq <= {word(ca+6), word(ca+4), word(ca+2), word(ca)}; ck <= cr; cc = 0; end end
	if (s0r !== s0k) begin c0 = c0 + 1; if (c0 == 6) begin s0q <= {word(s0a+2), word(s0a)}; s0k <= s0r; c0 = 0; end end
	if (smr !== smk) begin cm = cm + 1; if (cm == 6) begin smq <= {word(sma+6), word(sma+4), word(sma+2), word(sma)}; smk <= smr; cm = 0; end end
	if (ar !== ak) begin cu = cu + 1; if (cu == 6) begin aq <= word(aa); ak <= ar; cu = 0; end end
end

// DDR: a read's words come 20 clocks later, one a clock; BUSY only for a command that has to wait, as the framework's ports
reg [63:0] dmem [bit [28:0]];
reg [28:0] raddr; integer rleft = 0, rwait = 0, wleft = 0, i; reg [28:0] waddr;
// +RL: clocks to a read's first word; +WG: clocks the port takes no further command after a write
int rl = 20, wg = 0, wbusy = 0;
always_comb ddr.busy = (rleft != 0 || wbusy != 0) && (ddr.read || ddr.write);
initial begin ddr.rdata_ready = 0; ddr.rdata = 0; end
always @(posedge clk) begin : ddrm
	reg [63:0] w;
	ddr.rdata_ready <= 0;
	if (wbusy != 0) wbusy <= wbusy - 1;
	if (rleft != 0) begin
		if (rwait != 0) rwait = rwait - 1;
		else begin
			ddr.rdata <= dmem.exists(raddr) ? dmem[raddr] : {mix({raddr, 2'd3}), mix({raddr, 2'd2}), mix({raddr, 2'd1}), mix({raddr, 2'd0})};
			ddr.rdata_ready <= 1; raddr = raddr + 1; rleft = rleft - 1;
		end
	end else if (ddr.read && !ddr.busy && !ddr.rdata_ready) begin
		raddr = ddr.addr[31:3]; rleft = ddr.burstcnt; rwait = rl;
	end else if (ddr.write && !ddr.busy) begin
		if (wleft == 0) begin waddr = ddr.addr[31:3]; wleft = ddr.burstcnt; end
		wbusy <= wg;
		w = dmem.exists(waddr) ? dmem[waddr] : 64'd0;
		for (i = 0; i < 8; i = i + 1) if (ddr.byteenable[i]) w[8*i +: 8] = ddr.wdata[8*i +: 8];
		dmem[waddr] = w; waddr = waddr + 1; wleft = wleft - 1;
	end
end

reg [63:0] hbus = 0, hpix = 0, hsnd = 0, hmem = 0; integer nwr = 0, npix = 0, ndw = 0, nvb = 0, nobj = 0; reg vb_q = 0, lit = 0;
function [63:0] h(input [63:0] a, input [63:0] v); h = (a ^ v) * 64'h100000001b3; endfunction
always @(posedge clk) begin
	vb_q <= vblank; if (vblank && !vb_q) nvb = nvb + 1;
	if (!reset) begin
		hbus = h(hbus, {dut.cpu_word_addr, dut.cpu_data_out, dut.cpu_ds_n, dut.cpu_rw, dut.cpu_as_n});
		if (ce_pixel) begin hpix = h(hpix, {r, g, b, hsync, hblank, vsync, vblank}); if (!hblank && !vblank && {r, g, b} != 0) npix = npix + 1; end
		hsnd = h(hsnd, audio);
		hmem = h(hmem, {ca, s0a, cr, s0r, smr, ar});
		if (ddr.write) begin hmem = h(hmem, ddr.wdata ^ {ddr.addr, ddr.byteenable}); ndw = ndw + 1; end
		if (ddr.read && ddr.addr[31:20] >= 12'h381 && ddr.addr[31:20] < 12'h385) nobj = nobj + 1;
		if (!dut.cpu_rw && !dut.cpu_as_n) nwr = nwr + 1;
	end
end

// the sprite engine's deadline: the longest time for one entry, and the latest end of the list after its DMA starts, in clocks
integer spr = 0, spr_max = 0, list = 0, list_max = 0, drawn = 0; reg dv = 0; reg [4:0] sq = 0;
always @(posedge clk) begin
	dv <= dut.tc0200obj.dma_start; sq <= dut.tc0200obj.obj_state;
	list = list + 1; if (dut.tc0200obj.dma_start && !dv) list = 0;
	spr = spr + 1;
	if (dut.tc0200obj.obj_state == 8 && sq != 8) spr = 0;                 // ST_PRE_READ: the entry's start
	if (dut.tc0200obj.obj_state == 16 && sq != 16) drawn = drawn + 1;
	if (dut.tc0200obj.obj_state == 7 && sq != 7 && sq != 6 && spr > spr_max) spr_max = spr;
	if (dut.tc0200obj.obj_state == 0 && sq == 7 && list > list_max) list_max = list;
end
final $display("DEADLINE read %0d write %0d: entries drawn %0d, longest entry %0d clocks, list ends %0d clocks after DMA", rl, wg, drawn, spr_max, list_max);
initial begin
	void'($value$plusargs("RL=%d", rl)); void'($value$plusargs("WG=%d", wg));
	$readmemh("prog.hex", rom);
	if (!$value$plusargs("CLOCKS=%d", clocks)) clocks = 4000000;
	repeat (200) @(posedge clk); reset <= 0;
	for (cyc = 0; cyc < clocks; cyc = cyc + 1) begin
		@(posedge clk);
		if (cyc % 500000 == 499999) $display("HASH %0d bus %h pix %h snd %h mem %h", cyc + 1, hbus, hpix, hsnd, hmem);
	end
	$display("HASH end writes %0d frames %0d lit %0d ddr-writes %0d sprite-reads %0d", nwr, nvb, npix, ndw, nobj);
	$finish;
end
endmodule
