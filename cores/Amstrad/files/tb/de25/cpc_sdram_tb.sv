// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.v on a strict chip at pin level, with the real gate array (rtl/GA40010) and the core's own text for the clock
// enables, the tape loader, ioctl_wait and the video latch (cut out of Amstrad.sv and Amstrad_motherboard.v by
// cpc_sdram.sh). Modelled: the Z80's strobes on PHI_EN_N, the CRTC's address, the download lane, the tape player.
`timescale 1ps/1ps
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule

module cpc_sdram_tb;
parameter integer T = 15624, P = 11500;              // clk_sys period; SDRAM clock phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk_sys's; pin to register
parameter integer GAP = 5, RND = 0, NDL = 4096, SEED = 1, T_AC = 8000;   // T_AC: the chip's limit at CL2

// `pre`: two SDRAM clocks before clk_sys's first edge, so that the chip sees the pins' power-up level
reg clk_sys = 0, pre = 0;
initial begin repeat (4) #(T/2) pre = ~pre; forever #(T/2) clk_sys = ~clk_sys; end
reg sdclk = 0; always @(clk_sys, pre) sdclk <= #(P + DC) clk_sys | pre;

// ---- names the core's text uses
reg         locked = 0;
reg         ce_ref, ce_u765, ce_16;
wire        sdram_ready;
reg         reset = 1;
reg         ioctl_download = 0, ioctl_wr = 0, romdl_wait = 0, sna_download = 0;
reg  [24:0] ioctl_addr = 0;
reg   [7:0] ioctl_dout = 0, sna_rle_count = 0;
reg   [1:0] sna_rle_state = 0;
wire        ioctl_wait;
wire        tape_download = ioctl_download;
reg  [22:0] tape_last_addr = 0, tape_play_addr = 0;
reg   [7:0] tape_din = 0;
reg         tape_wr = 0, tape_reset;
wire        tape_wr_ack, tape_data_ack;
reg         tape_data_req = 0;
wire  [7:0] tape_dout;
wire [22:0] tape_addr;
wire [12:1] Fn = 0;
wire        cpu_n, ras_n, cas_n, cclk_en_n, phi_en_n;
wire        sync_filter = 0, crtc_shift = 0, crtc_de = 1;
reg  [14:0] crtc_vram_addr = 0, vram_addr = 0;
wire [15:0] vram_din;
`include "cpc_text.vh"
always @(posedge clk_sys) reset <= ~sdram_ready;

// ---- the gate array, for the sequencer's phase
reg         oe = 0, we = 0;
ga40010 ga(.clk(clk_sys), .cen_16(ce_16), .fast(1'b0), .RESET_N(~reset), .A(2'b00), .D(8'd0), .MREQ_N(~(oe | we)),
	.M1_N(1'b1), .RD_N(~oe), .IORQ_N(1'b1), .HSYNC_I(1'b0), .VSYNC_I(1'b0), .DISPEN(1'b1), .CCLK_EN_N(cclk_en_n),
	.PHI_EN_N(phi_en_n), .RAS_N(ras_n), .CAS_N(cas_n), .CPU_N(cpu_n), .SNA_LOAD(1'b0), .SNA_INKSEL(5'd0),
	.SNA_PALETTE(136'd0), .SNA_CONFIG(8'd0));

// ---- the controller
reg  [22:0] ca = 0;
reg   [7:0] cd = 0;
wire  [7:0] dout;
wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, CKE;
sdram dut(.SDRAM_DQ(dqf), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA), .SDRAM_nCS(nCS),
	.SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(CKE), .SDRAM_CLK(),
	.init(~locked), .clk(clk_sys), .clk_ph(clk_sys), .ready(sdram_ready), .clkref(ce_ref),
	.bank(2'd0), .din(cd), .dout(dout), .addr(ca), .oe(oe), .we(we),
	.vram_dout(vram_din), .vram_addr({5'b00000, 2'b10, vram_addr, 1'b0}), .vram_bank(2'd0),
	.tape_addr(tape_addr), .tape_din(tape_din), .tape_dout(tape_dout), .tape_wr(tape_wr), .tape_wr_ack(tape_wr_ack),
	.tape_rd(tape_data_req ^ tape_data_ack), .tape_rd_ack(tape_data_ack));

// ---- the pins, delayed to and from the chip
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
initial #1 begin   // the power-up level, which makes no event
	A_p = A; BA_p = BA; DQM_p = {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} = {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
cpc_sdram_model #(.T_AC(T_AC), .REF_GAP(7800000)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p),
	.we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;

// ---- contents: the chip starts with a pattern, `shadow` is what the CPU and the video must see of bank 0
function [15:0] pat(input [19:0] i); pat = i[15:0] * 16'd40503 ^ {i[19:16], 12'h5a3}; endfunction
function [7:0] tb(input [22:0] n); tb = n[7:0] * 8'd7 + n[15:8] * 8'd13 + 8'h5b; endfunction
reg [7:0] shadow [0:(1<<18)-1];
integer i, bad = 0, seed = SEED, ncpu = 0, nvid = 0, phase = 0, clash = 0, early = 0;
initial begin
	for (i = 0; i < (1 << 20); i = i + 1) chip.mem[i] = pat(i);
	for (i = 0; i < (1 << 17); i = i + 1) {shadow[2 * i + 1], shadow[2 * i]} = pat(i);
end
task automatic fail(input string s); begin
	bad = bad + 1; if (bad <= 8) $display("BENCH %s at %0t ps", s, $time);
end endtask

// ---- the Z80: a strobe rises on PHI_EN_N and the byte is taken 24 clocks later, the opcode fetch without a wait state
integer hold = 0, age = 0, quiet = 0;
reg     od = 0, wd = 0;
always @(posedge clk_sys) begin
	od <= oe; wd <= we; age <= age + 1;
	quiet <= reset ? 0 : quiet + 1;
	if (!reset && ((oe && !od) || (we && !wd)) && dut.q != 0) begin
		phase = phase + 1; if (phase == 1) fail("a CPU strobe rises outside slot 0");
	end
	if (sdram_ready && dut.mode != 0) begin early = early + 1; if (early == 1) fail("ready before the chip is started"); end
	if (oe && age == 23) begin
		ncpu = ncpu + 1;
		if (dout !== shadow[ca[17:0]]) fail($sformatf("CPU read %h: %h, wanted %h", ca, dout, shadow[ca[17:0]]));
	end
	if (reset) begin oe <= 0; we <= 0; hold <= 0; end
	else if (phi_en_n) begin
		if (hold > 0) begin hold <= hold - 1; if (hold == 1) begin oe <= 0; we <= 0; end end
		else if (quiet > 100 && $unsigned($random(seed)) % 4 != 0) begin
			ca = $unsigned($random(seed)) % (1 << 18);
			hold <= 2; age <= 0;
			if ($unsigned($random(seed)) % 3 == 0 && !(ca[17:16] == 2'b10 && ca[15:1] == vram_addr)) begin
				cd = $random(seed); shadow[ca[17:0]] = cd; we <= 1;
			end else oe <= 1;
		end
	end
end

// ---- the video: a new address each microsecond; the word must stand wherever the motherboard latches it
always @(posedge clk_sys) begin
	if (cclk_en_n) crtc_vram_addr <= crtc_vram_addr + 1'd1;
	if (quiet > 300 && cpu_n && !ras_n && !cas_n) begin
		nvid = nvid + 1;
		if (vram_din !== {shadow[{2'b10, vram_addr, 1'b1}], shadow[{2'b10, vram_addr, 1'b0}]})
			fail($sformatf("video word %h: %h", vram_addr, vram_din));
	end
end
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

// ---- the download lane: a strobe GAP + 2 clocks after the last, held while ioctl_wait is high (as the ColecoVision
// port's bench models sys/lw_lane.sv). RND: 1 to 40 clocks after the wait falls.
localparam [1:0] L_IDLE = 0, L_STB = 1, L_ACK = 2, L_NEXT = 3;
reg  [1:0] ps = L_IDLE;
reg        strobe = 0, wr = 0, seen = 0, go = 0;
integer    cnt = 0, need = 0, sent = 0;
always @(posedge clk_sys) begin
	case (ps)
		L_IDLE: begin strobe <= 0; if (go && sent < NDL) ps <= L_STB; end
		L_STB:  begin strobe <= 1; cnt <= 0; seen <= 0; need <= 1 + $unsigned($random(seed)) % 40; ps <= L_ACK; end
		L_ACK:  begin
			strobe <= 0;
			if (ioctl_wait) begin cnt <= 0; seen <= 1; end
			else if (cnt >= ((RND != 0 && seen) ? need : GAP) - 1) ps <= L_NEXT;
			else cnt <= cnt + 1;
		end
		L_NEXT: ps <= sent < NDL ? L_STB : L_IDLE;
	endcase
	wr <= strobe; ioctl_wr <= wr;
	if (strobe) begin ioctl_addr <= sent; ioctl_dout <= tb(sent); sent <= sent + 1; end
end

integer n, k;
initial begin
	#(5 * T + 1234 + ($unsigned(SEED) % 97) * 1111) locked = 1;
	wait (!reset); repeat (400) @(posedge clk_sys);
	#1 ioctl_download = 1; go = 1;
	wait (sent == NDL && ioctl_wr);
	@(posedge clk_sys); #1 ioctl_download = 0; go = 0;   // at once: the last byte still waits for its slot
	repeat (200) @(posedge clk_sys);
	if (chip.twrites != NDL) fail($sformatf("the download wrote %0d times for %0d bytes", chip.twrites, NDL));
	for (n = 0; n < NDL; n = n + 1) begin
		@(posedge clk_sys); #1 tape_data_req = ~tape_data_ack;
		k = 0;
		while (tape_data_ack !== tape_data_req && k < 1000) begin @(posedge clk_sys); #1 k = k + 1; end
		if (k >= 1000) begin fail("a tape read is never served"); n = NDL; end
		else if (tape_dout !== tb(n)) fail($sformatf("tape byte %0d: %h, wanted %h", n, tape_dout, tb(n)));
		repeat (4 + $unsigned($random(seed)) % 60) @(posedge clk_sys);
	end
	// the CPC 464's ROM and RAM share bank 2 with the tape: nothing there may have changed
	for (n = 0; n < (1 << 17); n = n + 1) if (chip.mem[{3'b010, n[16:0]}] !== pat({3'b010, n[16:0]})) begin
		fail($sformatf("the tape changed the 464's memory at word %h", n)); n = 1 << 17;
	end
	if (bad == 0 && chip.errors == 0 && clash == 0 && ncpu > NDL / 8 && nvid > NDL / 8)
		$display("PASS P %0d DC %0d DI %0d GAP %0d RND %0d: %0d tape bytes, %0d CPU reads, %0d video samples, longest refresh gap %0d ns",
			P, DC, DI, GAP, RND, NDL, ncpu, nvid, chip.worst / 1000);
	else $display("FAIL P %0d DC %0d DI %0d GAP %0d RND %0d: %0d bad, %0d outside slot 0, chip %0d, clash %0d, %0d reads, %0d video",
		P, DC, DI, GAP, RND, bad, phase, chip.errors, clash, ncpu, nvid);
	$finish;
end
initial begin #(64'd2000000 * T); #(64'd200 * NDL * T); $display("FAIL: the bench did not finish"); $finish; end
endmodule
