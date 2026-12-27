// SPDX-License-Identifier: GPL-3.0-or-later
// The DE10 text of the core and its DE25 text side by side, on one random 65C02 program (tb/de25/sv_lockstep.sh).
// The DE25 side has the real sdram_a5.sv and RAMs whose undefined words are random; bus, picture and sound must be equal.
`timescale 1ps/1ps

// ---- models both sides use ----
module pll(input refclk, input rst, output outclk_0, output outclk_1, output outclk_2, output locked);
assign outclk_0 = tb.clk_ram; assign outclk_1 = tb.clk_sys; assign outclk_2 = tb.clk_ram; assign locked = tb.locked;
endmodule

module hps_io #(parameter CONF_STR = "") (input clk_sys, input [383:0] HPS_BUS, inout [21:0] gamma_bus, output forced_scandoubler,
	output [1:0] buttons, output [127:0] status, input [15:0] status_menumask, output [10:0] ps2_key, output [31:0] joystick_0,
	output ioctl_download, output ioctl_wr, output [26:0] ioctl_addr, output [7:0] ioctl_dout, input ioctl_wait, output [15:0] ioctl_index);
assign forced_scandoubler = 0; assign buttons = 0; assign status = tb.status; assign ps2_key = 0; assign joystick_0 = tb.joy;
assign ioctl_download = tb.dl; assign ioctl_wr = tb.wr; assign ioctl_addr = tb.ad; assign ioctl_dout = tb.dout; assign ioctl_index = tb.idx;
endmodule

// ---- the DE10's: rtl/bram.vhd's altsyncram, new data on the writing port ----
module spram_de10 #(parameter addr_width = 8, data_width = 8) (input clock, input [addr_width-1:0] address,
	input [data_width-1:0] data, input wren, output reg [data_width-1:0] q);
reg [data_width-1:0] mem [0:2**addr_width-1];
always @(posedge clock) begin if (wren) mem[address] <= data; q <= wren ? data : mem[address]; end
endmodule
module dpram_de10 #(parameter addr_width = 8, data_width = 8) (input clock, input [addr_width-1:0] address_a, address_b,
	input [data_width-1:0] data_a, input wren_a, output reg [data_width-1:0] q_a, q_b);
reg [data_width-1:0] mem [0:2**addr_width-1];
always @(posedge clock) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? data_a : mem[address_a]; q_b <= mem[address_b]; end
endmodule
// rtl/sdram.sv's channel 0 as the core sees it: request taken at edge 1, the byte changes at edge 7
module sdram_de10(inout [15:0] SDRAM_DQ, output [12:0] SDRAM_A, output SDRAM_DQML, SDRAM_DQMH, output [1:0] SDRAM_BA,
	output SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS, SDRAM_CLK, SDRAM_CKE, input init, clk,
	input [24:0] ch0_addr, input ch0_rd, ch0_wr, input [7:0] ch0_din, output reg [7:0] ch0_dout, output reg ch0_busy);
reg [7:0] mem [0:524287]; reg [2:0] st = 0; reg ord = 0, owr = 0, we = 0; reg [24:0] a; reg [7:0] d;
always @(posedge clk) begin
	ord <= ord & ch0_rd; owr <= owr & ch0_wr;
	if (st == 0) begin
		ch0_busy <= 0;
		if ((~ord & ch0_rd) | (~owr & ch0_wr)) begin ord <= ch0_rd; owr <= ch0_wr; we <= ch0_wr; a <= ch0_addr; d <= ch0_din; ch0_busy <= 1; st <= 1; end
	end
	else begin
		st <= st == 6 ? 3'd0 : st + 1'd1;
		if (st == 6) begin ch0_busy <= 0; ch0_dout <= we ? d : mem[a[18:0]]; if (we) mem[a[18:0]] <= d; end
	end
end
endmodule

// ---- the DE25's: what the M20K leaves undefined is random here ----
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "", outdata_aclr_a = "",
	clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "", power_up_uninitialized = "", init_file = "",
	ram_block_type = "", intended_device_family = "", lpm_type = "", width_b = 1, widthad_b = 1, numwords_b = 2, address_reg_b = "",
	outdata_reg_b = "", outdata_aclr_b = "", clock_enable_input_b = "", clock_enable_output_b = "", read_during_write_mode_mixed_ports = "")
	(input clock0, clock1, input [widthad_a-1:0] address_a, input [width_a-1:0] data_a, input wren_a, output reg [width_a-1:0] q_a,
	input [widthad_b-1:0] address_b, output [width_b-1:0] q_b);
reg [width_a-1:0] mem [0:numwords_a-1];
always @(posedge clock0) begin if (wren_a) mem[address_a] <= data_a; q_a <= wren_a ? width_a'($urandom) : mem[address_a]; end
endmodule
module a5_tdp #(parameter ABITS = 8, BYTES = 1, BSIZE = 8, INIT = " ") (input clock, input [ABITS-1:0] address_a, address_b,
	input [BYTES*BSIZE-1:0] data_a, data_b, input wren_a, wren_b, input [BYTES-1:0] byteena_a, byteena_b,
	output reg [BYTES*BSIZE-1:0] q_a, q_b);
reg [BYTES*BSIZE-1:0] mem [0:2**ABITS-1];
initial if (BYTES != 1) $fatal(1, "a5_tdp model: one byte only");
always @(posedge clock) begin
	if (wren_b) $fatal(1, "a5_tdp model: port B only reads");
	if (wren_a) mem[address_a] <= data_a;
	q_a <= wren_a ? (BYTES*BSIZE)'($urandom) : mem[address_a];
	q_b <= wren_a && address_a == address_b ? (BYTES*BSIZE)'($urandom) : mem[address_b];
end
endmodule
module de25_sdram_clk(input clk, output SDRAM_CLK); assign SDRAM_CLK = clk; endmodule

// the SDRAM in whole clocks: a READ's word is at the pins for one edge, 3 clocks after the command left; random otherwise
module chip(input clk, input [2:0] cmd, input [12:0] A, input [1:0] BA, inout [15:0] DQ);
reg [15:0] mem [0:262143]; reg [12:0] row [0:3]; reg [15:0] o1, o2; reg v1 = 0, v2 = 0; integer refs = 0;
wire [17:0] ix = {A[4:0], row[BA]};   // the row is a[13:1], the column a[22:14]: 5 bits of it for 512 KB
assign DQ = tb.dq_oe ? 16'hzzzz : v2 ? o2 : tb.junk;
always @(posedge clk) begin
	v1 <= 0; v2 <= v1; o2 <= o1;
	case (cmd)
	3'b011: row[BA] <= A;
	3'b101: begin v1 <= 1; o1 <= mem[ix]; end
	3'b100: begin if (!A[11]) mem[ix][7:0] <= DQ[7:0]; if (!A[12]) mem[ix][15:8] <= DQ[15:8]; end
	3'b001: refs <= refs + 1;
	default: ;
	endcase
end
endmodule

module tb;
reg clk_ram = 0, clk_sys = 0, locked = 0, RESET = 1; reg [1:0] div = 0; reg [15:0] junk = 0;
initial forever begin
	#7812; clk_ram = 1; if (div == 3) clk_sys = 1; if (div == 1) clk_sys = 0; div = div + 1'd1;
	#7812; clk_ram = 0; junk = 16'($urandom);
end
reg [127:0] status = 0; reg [31:0] joy = 0; reg dl = 0, wr = 0; reg [26:0] ad = 0; reg [7:0] dout = 0; reg [15:0] idx = 0;

wire [7:0] r0, g0, b0, r1, g1, b1; wire hs0, vs0, de0, ce0, hs1, vs1, de1, ce1; wire [15:0] l0, a0, l1, a1; wire [6:0] u0, u1;
wire [12:0] A; wire [1:0] BA; tri [15:0] DQ; wire nras, ncas, nwe;
emu_de10 e0(.CLK_50M(clk_sys), .RESET(RESET), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .OSD_STATUS(1'b0),
	.VGA_R(r0), .VGA_G(g0), .VGA_B(b0), .VGA_HS(hs0), .VGA_VS(vs0), .VGA_DE(de0), .CE_PIXEL(ce0), .AUDIO_L(l0), .AUDIO_R(a0), .USER_OUT(u0));
emu_de25 e1(.CLK_50M(clk_sys), .RESET(RESET), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080), .USER_IN(7'h7F), .OSD_STATUS(1'b0),
	.VGA_R(r1), .VGA_G(g1), .VGA_B(b1), .VGA_HS(hs1), .VGA_VS(vs1), .VGA_DE(de1), .CE_PIXEL(ce1), .AUDIO_L(l1), .AUDIO_R(a1), .USER_OUT(u1),
	.SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_DQ(DQ), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_nWE(nwe));
wire dq_oe = e1.cart_rom.dq_oe;
chip u1c(.clk(clk_ram), .cmd({nras, ncas, nwe}), .A(A), .BA(BA), .DQ(DQ));

// ---- the comparison ----
integer bad = 0, cycles = 0, dmas = 0, dmarom = 0, admas = 0, nmis = 0, irqs = 0, lit = 0, snd = 0, over = 0;
reg chk = 0, od = 0, oa = 0, on = 0, oi = 0;
task diff(input [8*12:1] w, input [31:0] x, y);
	begin bad = bad + 1; if (bad <= 6) $display("  %0s: DE10 %h, DE25 %h at %0t, cpu %h", w, x, y, $time, e0.supervision.cpu_addr); end
endtask
`define CMP(w, x) if (e0.x !== e1.x) diff(w, 32'(e0.x), 32'(e1.x));
wire irq = e0.supervision.irq_timer_masked | e0.supervision.irq_adma_masked;
always @(posedge clk_sys) if (chk) begin
	cycles <= cycles + 1;
	`CMP("cpu_addr", supervision.cpu_addr) `CMP("cpu_dout", supervision.cpu_dout) `CMP("AB", supervision.AB) `CMP("cpu_we", supervision.cpu_we)
	`CMP("open_bus", supervision.open_bus) `CMP("vram_addr", supervision.vram_addr) `CMP("adma_sample", supervision.audio.adma_sample)
	`CMP("rom_mask", rom_mask) `CMP("palette", user_palette[127:96]) `CMP("palette", user_palette[95:64]) `CMP("palette", user_palette[63:32])
	`CMP("pixel", pixel) `CMP("last_pixel", last_pixel)
	if ({r0,g0,b0} !== {r1,g1,b1}) diff("RGB", {8'd0,r0,g0,b0}, {8'd0,r1,g1,b1});
	if ({hs0,vs0,de0,ce0} !== {hs1,vs1,de1,ce1}) diff("sync", {28'd0,hs0,vs0,de0,ce0}, {28'd0,hs1,vs1,de1,ce1});
	if ({l0,a0} !== {l1,a1}) diff("audio", {l0,a0}, {l1,a1});
	if (u0 !== u1) diff("USER_OUT", {25'd0,u0}, {25'd0,u1});
	// what the run reached
	od <= e0.supervision.dma_en; oa <= e0.supervision.adma_read; on <= e0.supervision.nmi_masked; oi <= irq;
	if (e0.supervision.dma_en && !od) begin dmas <= dmas + 1; if (e0.supervision.dma_dir && e0.supervision.dma_addr[15]) dmarom <= dmarom + 1; end
	if (e0.supervision.adma_read && !oa) admas <= admas + 1;
	if (e0.supervision.nmi_masked && !on) nmis <= nmis + 1;
	if (irq && !oi) irqs <= irqs + 1;
	if (e0.pixel != 0 && de0) lit <= lit + 1;
	if (l0 != 0) snd <= snd + 1;
end

// ---- the program: random instructions in the fixed bank, a handler that acknowledges both interrupts ----
reg [7:0] img [0:524287]; integer sz, p, i, k, n;
function integer rnd(input integer m); rnd = int'($urandom & 32'h7FFFFFFF) % m; endfunction
task b(input integer v); begin img[p] = v[7:0]; p = p + 1; end endtask
task op(input integer o, input integer a); begin b(o); b(a); b(a >> 8); end endtask
task st(input integer a, input integer v); begin b('hA9); b(v); op('h8D, a); end endtask
function integer wr_a(input integer x);   // work RAM above the stack, or video RAM
	wr_a = rnd(2) != 0 ? 'h0200 + rnd('h1C00) : 'h4000 + rnd('h1F00); endfunction
function integer rd_a(input integer x);
	case (rnd(8))
	0: rd_a = 'h2000 + rnd(64);
	1: rd_a = 'h6000 + rnd('h1F00);
	2, 3, 4: rd_a = 'h8000 + rnd('h7E00);
	default: rd_a = wr_a(0);
	endcase endfunction
task build(input integer size); begin
	sz = size; for (i = 0; i < sz; i = i + 1) img[i] = 8'($urandom);
	p = sz - 'h4000;
	b('hA2); b('hFF); b('h9A); b('hD8); st('h2026, 'h0F); b('h58);
	while (p < sz - 'h100) case (rnd(24))
		0: op('h8D, wr_a(0));                                             // STA abs
		1: op('h9D, wr_a(0));                                             // STA abs,X
		2, 3: op('hAD, rd_a(0));                                          // LDA abs
		4: op('hBD, rd_a(0));                                             // LDA abs,X
		5: op('h6D, rd_a(0));                                             // ADC
		6: op('h4D, rd_a(0));                                             // EOR
		7: op('hEE, wr_a(0));                                             // INC abs
		8: begin b('hA2); b(rnd(256)); end                                // LDX #
		9: begin b('h48); op('hAD, rd_a(0)); b('h68); end                 // PHA, LDA, PLA
		10: begin b('hD0); b(3); op('h8D, wr_a(0)); end                   // BNE over a STA
		11: begin b('hE8); b('hC8); end                                   // INX, INY
		12: begin n = 'hC000 + (p + 3) % 'h4000; op('h20, n); b('h68); b('h68); end   // JSR to the next, two PLA
		13, 14: st('h2010 + rnd(8), rnd(256));                            // the two squares
		15: st('h2028 + rnd(3), rnd(256));                                // the noise
		16: begin                                                         // the sound DMA
			st('h2018, rnd(256)); st('h2019, 'h80 + rnd(128)); st('h201A, 1 + rnd(3)); st('h201B, rnd(32) * 4); st('h201C, 'h80); end
		17: if (rnd(3) == 0) begin                                        // the block DMA: anything to video RAM, or back to work RAM
			k = rnd(4); st('h2008, rnd(256)); st('h2009, k != 0 ? 'h80 + rnd(128) : 2 + rnd(12));
			st('h200A, rnd(256)); st('h200B, (k != 0 ? 'h40 : 0) + rnd(32)); st('h200C, 1 + rnd(20)); st('h200D, 'h80); end
		18: st('h2023, rnd(40));                                          // the timer
		19: begin                                                         // bank, interrupts, prescaler: it blanks the frame, so only
			op('hAD, 'h2020); b('h29); b('h0C); b('hD0); b(5);            // while the pad holds two bits (LDA, AND, BNE over the store)
			st('h2026, rnd(256) | 8); end
		20: st('h2021, rnd(256));
		21: st('h2022, rnd(256));
		22: if (rnd(6) == 0) st('h2000 + rnd(2), 160); else st('h2002 + rnd(2), rnd(256));
		default: st('h6000 + rnd('h1F00), rnd(256));                      // open bus
	endcase
	op('h4C, 'hC000);
	p = sz - 'h40; b('h48); op('hAD, 'h2024); op('hAD, 'h2025); b('h68); b('h40);
	p = sz - 6; b('hC0); b('hFF); b('h00); b('hC0); b('hC0); b('hFF);
end endtask

// one byte of the host's player at GAP 5; the controller must be ready again before the next, whatever ioctl_wait said
task put(input integer x, input [7:0] v); begin
	@(posedge clk_sys); if (e1.ioctl_wait) over = over + 1;
	ad <= 27'(x); dout <= v; wr <= 1; @(posedge clk_sys); wr <= 0; repeat (3) @(posedge clk_sys);
end endtask
task load(input integer size); begin
	chk = 0; build(size); idx <= 1; @(posedge clk_sys); dl <= 1; repeat (8) @(posedge clk_sys);
	for (n = 0; n < sz; n = n + 1) put(n, img[n]);
	repeat (8) @(posedge clk_sys);
	for (n = 0; n < sz; n = n + 1) begin
		if ((n % 2 != 0 ? u1c.mem[n >> 1][15:8] : u1c.mem[n >> 1][7:0]) !== img[n] || e0.cart_rom.mem[n] !== img[n]) begin
			bad = bad + 1; if (bad < 6) $display("  cartridge byte %h: %h, DE10 model %h, DE25 chip %h", n, img[n], e0.cart_rom.mem[n], u1c.mem[n >> 1]); end
	end
	chk = 1; dl <= 0; @(posedge clk_sys);
end endtask

integer len, seed, rounds, r, j;
initial begin
	if (!$value$plusargs("LEN=%d", len)) len = 1000000;     // clk_sys per round
	if (!$value$plusargs("SEED=%d", seed)) seed = 1;
	if (!$value$plusargs("ROUNDS=%d", rounds)) rounds = 6;
	r = int'($urandom(seed));
	#1000000 locked = 1; #215000000;                       // the controller's start-up
	repeat (4) @(posedge clk_sys); RESET <= 0;
	load('h10000);
	for (r = 0; r < rounds; r = r + 1) begin
		if (r == 3) load('h40000);                         // the larger map: the link register's banks
		for (j = 0; j < 8; j = j + 1) begin
			repeat (len / 8) @(posedge clk_sys);
			joy <= $urandom;
			// custom palette, scandoubler and HQ2x, Flickerblend, frame rate
			status[7] <= 1'($urandom); status[3:2] <= 2'($urandom); status[20] <= 1'($urandom); status[21] <= 1'($urandom);
		end
		idx <= 3; @(posedge clk_sys); dl <= 1; for (n = 0; n < 16; n = n + 1) put(n, 8'($urandom)); @(posedge clk_sys); dl <= 0;
		status[0] <= 1; repeat (3 + r) @(posedge clk_sys); status[0] <= 0;     // resets at every phase of sys_div
	end
	repeat (1000) @(posedge clk_sys);
	#1;
	for (n = 0; n < 8192; n = n + 1) begin
		if (e0.supervision.wram.mem[n] !== e1.supervision.wram.ram.plain.ram.mem[n]) diff("work RAM", n, 0);
		if (e0.supervision.vram.mem[n] !== e1.supervision.vram.ram.mem[n]) diff("video RAM", n, 0);
	end
	for (n = 0; n < 32768; n = n + 1) if (e0.vbuffer.mem[n] !== e1.vbuffer.ram.mem[n]) diff("last frame", n, 0);
	$display("%0d clk_sys compared, %0d differences; block DMAs %0d (%0d from the cartridge), sound DMA reads %0d, NMIs %0d, IRQs %0d, lit pixels %0d, sound %0d, refreshes %0d, wait still up at GAP %0d",
		cycles, bad, dmas, dmarom, admas, nmis, irqs, lit, snd, u1c.refs, over);
	if (bad != 0) $display("BAD");
	else if (dmas < 20 || dmarom < 10 || admas < 100 || nmis < 10 || irqs < 20 || lit < 1000 || snd < 1000) $display("BAD: the program did not reach enough");
	else $display("OK");
	$finish;
end
endmodule
