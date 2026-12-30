// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/heavyunit_ram.sh: each module whose RAM or ROM has a DE25 form beside its DE10 text (*_de10), random traffic on both.
`timescale 1ns/1ps
module heavyunit_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer s = 7, wrong = 0, reads = 0, same = 0, hits = 0, seen = 0, rows = 0, i, k, seed = 1;
reg rst = 1, on = 0;
task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong < 12) $display("FAIL %0s at %0t", w, $time); end endtask
`define EQ(a, b, w) if ((a) !== (b)) fail(w);

// ---- the three CPUs' RAMs and the renderer's reads, now and then of the word that is being written
reg rv = 0, rw = 0; reg [1:0] rc = 0; reg [15:0] ra = 16'hC000; reg [7:0] rd = 0; reg [8:0] oa = 0, pa = 0; reg [9:0] ta = 0;
wire i1, i0, r1, r0, v1, v0; wire [7:0] q1, q0; wire [63:0] o1, o0; wire [31:0] t1, t0;
`define MEM(n) .clk(clk), .reset(rst), .init_done(i``n), .idle(), .req_valid(rv), .req_ready(r``n), .req_cpu(rc), .req_write(rw), .req_addr(ra), .req_data(rd), \
	.main_bank(3'd0), .sub_bank(2'd0), .sound_bank(2'd0), .rsp_valid(v``n), .rsp_data(q``n), .rom_req_valid(), .rom_req_ready(1'b0), .rom_req_addr(), .rom_rsp_valid(1'b0), \
	.rom_rsp_data(8'd0), .object_addr(oa), .object_data(o``n), .tile_addr(ta), .tile_code(t``n[7:0]), .tile_attr(t``n[15:8]), .palette_addr(pa), .palette_low(t``n[23:16]), .palette_ext(t``n[31:24])
heavyunit_memory      mn(`MEM(1));
heavyunit_memory_de10 mo(`MEM(0));
always @(negedge clk) if (on) begin
	`EQ({i1, r1, v1}, {i0, r0, v0}, "memory, a handshake")
	if (v0) begin reads = reads + 1; `EQ(q1, q0, "memory, a CPU's data") end
	`EQ(o1, o0, "memory, a sprite") `EQ(t1, t0, "memory, a tile or a colour")
	#1 rv = 0; oa = $random(s); ta = $random(s); pa = $random(s);
	if (r0 && ($random(s) & 3)) begin
		rv = 1; rw = $random(s); rd = $random(s); rc = $random(s); if (rc == 3) rc = 1;
		ra = 16'hC000 + ($random(s) & 16'h3FFF); if ($random(s) & 1) ra = ra & 16'hFF0F;
		if (rw && ($random(s) & 1)) begin
			same = same + 1; oa = {ra[11], ra[7:0]}; ta = ra[9:0]; pa = ra[8:0];
		end
	end
end

// ---- the 8051 with its microcode and its RAM: a program of random bytes after MOV IE, pins and commands, a new one after each reset
reg [2:0] div = 0; always @(posedge clk) div <= div + 1; wire cen = div == 7;
reg mr = 1, cp = 0; reg [7:0] cd = 0, p2 = 0, p3 = 0; wire [11:0] a1, a0; wire [127:0] m1, m0;
function [7:0] rom(input [11:0] a); reg [31:0] h; begin h = (a + seed * 4099) * 32'h9E3779B1; h = (h ^ (h >> 15)) * 32'h85EBCA77; rom = a == 0 ? 8'h75 : a == 1 ? 8'hA8 : a == 2 ? 8'h9F : h[27:20]; end endfunction      // the first instruction allows interrupts
`define MCU(n) .clk(clk), .reset(mr), .osc_cen(cen), .rom_addr(a``n), .rom_data(rom(a``n)), .command(cd), .command_pending(cp), .p2_ext(p2), .p3_ext(p3), \
	.command_ack(m``n[0]), .response_write(m``n[1]), .response_data(m``n[9:2]), .input_select(m``n[11:10]), .dip_select(m``n[13:12]), .sub_release(m``n[14]), .coin_outputs(m``n[18:15]), \
	.p0(m``n[26:19]), .p1(m``n[34:27]), .p2(m``n[42:35]), .p3(m``n[50:43]), .debug_pc(m``n[66:51]), .debug_sfr_addr(m``n[74:67]), .debug_sfr_data(m``n[82:75]), .debug_sfr_write(m``n[83])
heavyunit_mermaid      cn(`MCU(1)); assign m1[127:84] = {cn.ram_we, cn.ram_addr, cn.ram_data, cn.ram_q, 20'd0};
heavyunit_mermaid_de10 co(`MCU(0)); assign m0[127:84] = {co.ram_we, co.ram_addr, co.ram_data, co.ram_q, 20'd0};
reg was [0:32767]; integer t = 0, up = 0;
always @(negedge clk) if (on) begin
	if (up > 2) begin `EQ({a1, m1}, {a0, m0}, "8051") `EQ(cn.core.u_ctrl.ucode_data, co.core.u_ctrl.ucode_data, "8051, a word of microcode") end
	up = up + 1; t = t + 1; mr = (t % 6000) < 1300;                              // the reset clears the RAM: 128 clocks and more
	if (t % 6000 == 0) begin seed = seed + 1; end
	if (!mr && co.core.u_ctrl.uaddr !== 15'hx && !was[co.core.u_ctrl.uaddr]) begin was[co.core.u_ctrl.uaddr] = 1; rows = rows + 1; end
	if (($random(s) & 63) == 0) begin cp = $random(s); cd = $random(s); p2 = $random(s); p3 = $random(s); end
end

// ---- the scores' two ports: a read of a word the other port writes gets the new one here, the old one there
reg [5:0] b0 = 0, b1 = 0; reg [7:0] e0 = 0, e1 = 0; reg w0 = 0, w1 = 0; wire [7:0] x0, x1, y0, y1;
dpram_hs      #(.dWidth(8), .aWidth(6)) hn(.clk(clk), .addr_a(b0), .we_a(w0), .d_a(e0), .q_a(x0), .addr_b(b1), .we_b(w1), .d_b(e1), .q_b(x1));
dpram_hs_de10 #(.dWidth(8), .aWidth(6)) ho(.clk(clk), .addr_a(b0), .we_a(w0), .d_a(e0), .q_a(y0), .addr_b(b1), .we_b(w1), .d_b(e1), .q_b(y1));
reg k0 = 0, k1 = 0; reg [7:0] l0 = 0, l1 = 0;
always @(posedge clk) begin k0 <= w1 && !w0 && b0 == b1; k1 <= w0 && !w1 && b0 == b1; l0 <= e0; l1 <= e1; if (w0 ^ w1 && b0 == b1) hits <= hits + 1; end
always @(negedge clk) if (on) begin
	`EQ(x0, (k0 ? l1 : y0), "scores, port a") `EQ(x1, (k1 ? l0 : y1), "scores, port b")
	b0 = $random(s) & 15; b1 = $random(s) & 15; e0 = $random(s); e1 = $random(s); w0 = ($random(s) & 3) == 0; w1 = ($random(s) & 3) == 0 && !(w0 && b0 == b1);
end

// ---- the credits' ROM: every address on both ports, with the enable coming and going
reg ce = 1; reg [11:0] ma = 0; reg [5:0] ro = 0; reg [7:0] fa = 0; wire [5:0] u1, u0; wire [4:0] f1, f0;
credits_rom      dn(.clk(clk), .ce(ce), .map_addr(ma), .row(ro), .font_addr(fa), .cell_q(u1), .font_q(f1));
credits_rom_de10 dd(.clk(clk), .ce(ce), .map_addr(ma), .row(ro), .font_addr(fa), .cell_q(u0), .font_q(f0));
always @(negedge clk) if (on) begin
	`EQ({u1, f1}, {u0, f0}, "the credits' ROM")
	if (u0[4:0] != 0) seen = seen + 1;
	if (ce) begin ma = ma + 12'd1; fa = fa + 8'd1; if (fa == 0) ro = ro + 6'd1; end
	ce = ($random(s) & 3) != 0;
end

initial begin
	#1; for (i = 0; i < 64; i = i + 1) begin hn.ram[i] = 0; ho.ram[i] = 0; end
	for (i = 0; i < 32768; i = i + 1) was[i] = 0;
	for (i = 0; i < 128; i = i + 1) begin cn.ram.memory[i] = 0; co.ram.memory[i] = 0; end
	// the microcode: the words are the file's, and what was left out is empty
	for (i = 0; i < 32768; i = i + 1) if (i < 20480 ? cn.core.u_ctrl.ucode_rom[i] !== co.core.u_ctrl.ucode_rom[i] : co.core.u_ctrl.ucode_rom[i] !== 48'd0) fail("a word of the microcode");
	repeat (1400) @(negedge clk); rst = 0;
	while (!i0) @(negedge clk);
	repeat (4) @(negedge clk); on = 1; repeat (800000) @(negedge clk);
	for (i = 20480; i < 32768; i = i + 1) if (was[i]) fail("the microcode left its first 20480 words");
	if (wrong == 0 && reads > 100000 && same > 10000 && hits > 1000 && seen > 1000 && rows > 1500)
		$display("PASS heavyunit_ram: %0d CPU reads, %0d writes under a renderer's read, %0d words of microcode run, %0d meetings on the two-port RAM", reads, same, rows, hits);
	else $display("FAIL heavyunit_ram: %0d wrong (%0d reads, %0d writes, %0d words of microcode, %0d hits, %0d letters)", wrong, reads, same, rows, hits, seen);
	$finish;
end
endmodule
