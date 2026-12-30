// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/dec8_ram.sh: each module whose RAM or ROM has a DE25 form beside its DE10 text (*_de10), random traffic on both.
`timescale 1ns/1ps
module dec8_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer s = 7, wrong = 0, same = 0, hits = 0, seen = 0, rows = 0, words = 0, i, seed = 1;
reg on = 0;
task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong < 12) $display("FAIL %0s at %0t", w, $time); end endtask
`define EQ(a, b, w) if ((a) !== (b)) fail(w);

// ---- the video RAMs: the CPU's port with byte enables and the renderer's, now and then of the word that is being written. The CPU's
// answer during its own write is not compared: the DE10's RAM and upstream's text for Verilator differ there, and nothing looks at it
reg [9:0] ra = 0, rb = 0; reg [15:0] rd = 0; reg [1:0] be = 0; reg rw = 0, rw_q = 0; wire [15:0] a1, a0, b1, b0;
d8_dpram      #(.AW(10), .DW(16)) vn(.clk(clk), .addr_a(ra), .d_a(rd), .we_a(rw), .be_a(be), .q_a(a1), .addr_b(rb), .q_b(b1));
d8_dpram_de10 #(.AW(10), .DW(16)) vo(.clk(clk), .addr_a(ra), .d_a(rd), .we_a(rw), .be_a(be), .q_a(a0), .addr_b(rb), .q_b(b0));
always @(posedge clk) rw_q <= rw;
always @(negedge clk) if (on) begin
	if (!rw_q) `EQ(a1, a0, "video RAM, the CPU's port")
	`EQ(b1, b0, "video RAM, the renderer's port")
	ra = $random(s) & 10'h30F; rd = $random(s); be = $random(s); rw = $random(s); rb = ($random(s) & 3) ? $random(s) & 10'h30F : ra;
	if (rw && be != 0 && ra == rb) same = same + 1;
end

// ---- the 8051 with its microcode and its RAM: random bytes after MOV IE, pins that change, a new program after each reset
function [7:0] mix(input [31:0] a); reg [31:0] h; begin h = (a + seed * 70001) * 32'h9E3779B1; h = (h ^ (h >> 15)) * 32'h85EBCA77; mix = h[27:20]; end endfunction
reg [2:0] div = 0; always @(posedge clk) div <= div == 5 ? 3'd0 : div + 3'd1; wire cen = div == 5;
reg mr = 1, lw = 0, i0 = 1, i1 = 1; reg [11:0] la = 0; reg [7:0] ld = 0, p0 = 0, pf = 0, p1 = 0, p3 = 0; wire [48:0] m1, m0; reg [47:0] uw1, uw0;
`define MCU(n) .clk(clk), .rst_n(!mr), .cen(cen), .i_int0n(i0), .i_int1n(i1), .i_p0(p0), .i_p0_force(pf), .i_p1(p1), .i_p2(8'hFF), .i_p3(p3), \
	.o_p0(m``n[7:0]), .o_p1(m``n[15:8]), .o_p2(m``n[23:16]), .o_p3(m``n[31:24]), .o_sfr_wr(m``n[32]), .o_sfr_wa(m``n[40:33]), .o_sfr_wd(m``n[48:41]), .o_xacc(), \
	.i_rom_we(lw), .i_rom_addr(la), .i_rom_din(ld)
d8_mcu      cn(`MCU(1));
d8_mcu_de10 co(`MCU(0));
wire [40:0] r1 = {cn.rom_addr, cn.ram_we, cn.ram_addr, cn.ram_data, cn.ram_q}, r0 = {co.rom_addr, co.ram_we, co.ram_addr, co.ram_data, co.ram_q};
reg was [0:32767]; integer t = 0, up = 0;
always @(negedge clk) if (on) begin
	if (up > 2) begin `EQ({m1, r1}, {m0, r0}, "8051") `EQ(cn.u_mcu.u_ctrl.ucode_data, co.u_mcu.u_ctrl.ucode_data, "8051, a word of microcode") end
	up = up + 1; t = t + 1;
	if (t % 20000 == 1) seed = seed + 1;
	mr = (t % 20000) < 4400;                                                    // the reset clears the RAM; the program goes in meanwhile
	la = t % 20000; ld = la == 0 ? 8'h75 : la == 1 ? 8'hA8 : la == 2 ? 8'h9F : mix(la); lw = (t % 20000) < 4096;
	if (!mr && co.u_mcu.u_ctrl.uaddr !== 15'hx && !was[co.u_mcu.u_ctrl.uaddr]) begin was[co.u_mcu.u_ctrl.uaddr] = 1; rows = rows + 1; end
	if (($random(s) & 63) == 0) begin p0 = $random(s); pf = $random(s) & $random(s); p1 = $random(s); p3 = $random(s); i0 = $random(s); i1 = $random(s); end
end

// ---- the 6502 and its microcode: random bytes, interrupts, both orders of the opcode's bits
reg cr = 1, ce = 0, iq = 0, nm = 0, od = 0; wire [26:0] c1, c0; wire [15:0] ad1 = c1[15:0], ad0 = c0[15:0]; reg [7:0] di = 0;
`define CPU(n) .rst(cr), .clk(clk), .cen(ce), .irq(iq), .nmi(nm), .opdec(od), .wr(c``n[16]), .rd(c``n[17]), .fetch(c``n[18]), .addr(c``n[15:0]), .din(di), .dout(c``n[26:19])
jt65c02      #(.DECO222(1)) pn(`CPU(1));
jt65c02_de10 #(.DECO222(1)) po(`CPU(0));
reg wax [0:4095]; integer q = 0;
always @(negedge clk) if (on) begin
	if (q > 3) begin `EQ(c1, c0, "6502") `EQ({pn.u_ctrl.uaddr, pn.u_ctrl.ucode_data}, {po.u_ctrl.uaddr, po.u_ctrl.ucode_data}, "6502, a word of microcode") end
	if (q > 3 && po.u_ctrl.uaddr !== 12'hx && !wax[po.u_ctrl.uaddr]) begin wax[po.u_ctrl.uaddr] = 1; words = words + 1; end
	q = q + 1; cr = (q % 9000) < 40; ce = q % 3 == 0; di = mix({16'd1, ad0} + (q / 9000) * 77777);
	if (cr) od = (q / 9000);
	if (($random(s) & 127) == 0) begin iq = $random(s); nm = $random(s); end
end

// ---- the scores' two ports: a read of a word the other port writes gets the new one here, the old one there
reg [5:0] ha = 0, hb = 0; reg [7:0] e0 = 0, e1 = 0; reg w0 = 0, w1 = 0; wire [7:0] x0, x1, y0, y1;
dpram_hs      #(.dWidth(8), .aWidth(6)) hn(.clk(clk), .addr_a(ha), .we_a(w0), .d_a(e0), .q_a(x0), .addr_b(hb), .we_b(w1), .d_b(e1), .q_b(x1));
dpram_hs_de10 #(.dWidth(8), .aWidth(6)) ho(.clk(clk), .addr_a(ha), .we_a(w0), .d_a(e0), .q_a(y0), .addr_b(hb), .we_b(w1), .d_b(e1), .q_b(y1));
reg k0 = 0, k1 = 0; reg [7:0] l0 = 0, l1 = 0;
always @(posedge clk) begin k0 <= w1 && !w0 && ha == hb; k1 <= w0 && !w1 && ha == hb; l0 <= e0; l1 <= e1; if (w0 ^ w1 && ha == hb) hits <= hits + 1; end
always @(negedge clk) if (on) begin
	`EQ(x0, (k0 ? l1 : y0), "scores, port a") `EQ(x1, (k1 ? l0 : y1), "scores, port b")
	ha = $random(s) & 15; hb = $random(s) & 15; e0 = $random(s); e1 = $random(s); w0 = ($random(s) & 3) == 0; w1 = ($random(s) & 3) == 0;
end

// ---- the credits' ROM: every address on both ports, with the enable coming and going
reg en = 1; reg [11:0] ma = 0; reg [5:0] ro = 0; reg [7:0] fa = 0; wire [5:0] u1, u0; wire [4:0] f1, f0;
credits_rom      dn(.clk(clk), .ce(en), .map_addr(ma), .row(ro), .font_addr(fa), .cell_q(u1), .font_q(f1));
credits_rom_de10 dd(.clk(clk), .ce(en), .map_addr(ma), .row(ro), .font_addr(fa), .cell_q(u0), .font_q(f0));
always @(negedge clk) if (on) begin
	`EQ({u1, f1}, {u0, f0}, "the credits' ROM")
	if (u0[4:0] != 0) seen = seen + 1;
	if (en) begin ma = ma + 12'd1; fa = fa + 8'd1; if (fa == 0) ro = ro + 6'd1; end
	en = ($random(s) & 3) != 0;
end

initial begin
	#1; for (i = 0; i < 64; i = i + 1) begin hn.ram[i] = 0; ho.ram[i] = 0; end
	for (i = 0; i < 1024; i = i + 1) begin vo.mem[i] = 0; vn.g_lane[0].mem_a[i] = 0; vn.g_lane[0].mem_b[i] = 0; vn.g_lane[1].mem_a[i] = 0; vn.g_lane[1].mem_b[i] = 0; end
	for (i = 0; i < 32768; i = i + 1) was[i] = 0;
	for (i = 0; i < 4096; i = i + 1) wax[i] = 0;
	// the 8051's words are the file's, and what was left out is empty
	for (i = 0; i < 32768; i = i + 1) if (i < 20480 ? cn.u_mcu.u_ctrl.ucode_rom[i] !== co.u_mcu.u_ctrl.ucode_rom[i] : co.u_mcu.u_ctrl.ucode_rom[i] !== 48'd0) fail("a word of the 8051's microcode");
	for (i = 0; i < 4096; i = i + 1) if (pn.u_ctrl.ucode_rom[i] !== po.u_ctrl.ucode_rom[i]) fail("a word of the 6502's microcode");
	repeat (20) @(negedge clk); on = 1; repeat (900000) @(negedge clk);
	for (i = 20480; i < 32768; i = i + 1) if (was[i]) fail("the microcode left its first 20480 words");
	if (wrong == 0 && same > 10000 && hits > 1000 && seen > 1000 && rows > 1500 && words > 500)
		$display("PASS dec8_ram: %0d writes under a renderer's read, %0d and %0d words of microcode run, %0d meetings on the two-port RAM", same, rows, words, hits);
	else $display("FAIL dec8_ram: %0d wrong (%0d writes, %0d and %0d words of microcode, %0d hits, %0d letters)", wrong, same, rows, words, hits, seen);
	$finish;
end
endmodule
