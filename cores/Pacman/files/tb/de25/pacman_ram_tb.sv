// SPDX-License-Identifier: GPL-3.0-or-later
// pacman_ram_a5, pacman_sdp_a5, pacman_spe_a5 and the ROMs' a5_dpram_difclk beside the DE10's altsyncram (pacman_dpram_model),
// all on one clock as the core clocks them. rtl/dpram.vhd sets no mixed-port mode: what a port reads of a word the other writes on
// the same edge is undefined on the DE10, and is not compared (nor is an output that still holds such an answer).
// As in the core: port A of the program RAM does not write while the score system has port B (enable_b).
`timescale 1ns/1ps
module pacman_ram_tb;
reg clk = 0; always #20 clk = ~clk;
reg wa = 0, wb = 0, ea = 0, eb = 0; reg [3:0] aa = 0, ab = 0; reg [7:0] da = 0, db = 0;
wire [7:0] t0a, t0b, t1a, t1b, s0, s1, v0, v1, p0, p1, r0, r1;
// the program RAM: port A plain, port B with an enable
pacman_dpram_model #(.AW(4)) m_tdp(.address_a(aa), .address_b(ab), .clock_a(clk), .clock_b(clk), .enable_a(1'b1), .enable_b(eb),
	.wren_a(wa & ~eb), .wren_b(wb), .data_a(da), .data_b(db), .q_a(t0a), .q_b(t0b));
pacman_ram_a5 #(.AW(4), .DW(8)) d_tdp(.clock(clk), .wren_a(wa & ~eb), .address_a(aa), .data_a(da), .q_a(t1a),
	.enable_b(eb), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(t1b));
// the sprite line buffer: port A writes with an enable, port B reads with the same one
pacman_dpram_model #(.AW(4)) m_sdp(.address_a(aa), .address_b(ab), .clock_a(clk), .clock_b(clk), .enable_a(ea), .enable_b(ea),
	.wren_a(wa), .wren_b(1'b0), .data_a(da), .data_b(8'd0), .q_a(), .q_b(s0));
pacman_sdp_a5 #(.AW(4), .DW(8)) d_sdp(.clock(clk), .we(wa & ea), .wa(aa), .d(da), .re(ea), .ra(ab), .q(s1));
// sprite positions and sound registers: the write port with an enable, the read port without
pacman_dpram_model #(.AW(4)) m_reg(.address_a(aa), .address_b(ab), .clock_a(clk), .clock_b(clk), .enable_a(ea), .enable_b(1'b1),
	.wren_a(wa), .wren_b(1'b0), .data_a(da), .data_b(8'd0), .q_a(), .q_b(v0));
pacman_sdp_a5 #(.AW(4), .DW(8)) d_reg(.clock(clk), .we(wa & ea), .wa(aa), .d(da), .re(1'b1), .ra(ab), .q(v1));
// Ali Baba's RAM: one port with an enable
pacman_dpram_model #(.AW(4)) m_spe(.address_a(aa), .address_b(aa), .clock_a(clk), .clock_b(clk), .enable_a(ea), .enable_b(1'b0),
	.wren_a(wa), .wren_b(1'b0), .data_a(da), .data_b(8'd0), .q_a(p0), .q_b());
pacman_spe_a5 #(.AW(4), .DW(8)) d_spe(.clock(clk), .enable(ea), .wren(wa), .address(aa), .data(da), .q(p1));
// a ROM: the download writes, the board reads
pacman_dpram_model #(.AW(4)) m_rom(.address_a(aa), .address_b(ab), .clock_a(clk), .clock_b(clk), .enable_a(1'b1), .enable_b(1'b1),
	.wren_a(wa), .wren_b(1'b0), .data_a(da), .data_b(8'd0), .q_a(), .q_b(r0));
a5_dpram_difclk #(.addr_width_a(4), .data_width_a(8), .addr_width_b(4), .data_width_b(8)) d_rom(.clock0(clk), .address_a(aa), .data_a(da),
	.enable_a(1'b1), .wren_a(wa), .q_a(), .cs_a(1'b1), .clock1(clk), .address_b(ab), .data_b(8'd0), .enable_b(1'b1), .wren_b(1'b0), .q_b(r1), .cs_b(1'b1));

reg bad_ta = 0, bad_tb = 0, bad_s = 0, bad_v = 0, bad_r = 0;
always @(posedge clk) begin
	bad_ta <= eb && wb && aa == ab;                       // A reads what B writes
	if (eb) bad_tb <= wa && !eb && aa == ab;              // cannot happen: A does not write then
	if (ea) bad_s <= wa && aa == ab;
	bad_v <= wa && ea && aa == ab;
	bad_r <= wa && aa == ab;
end
integer i, n = 0, nt = 0, ns = 0, nv = 0, np = 0, nr = 0, hb = 0, hp = 0;
initial begin
	for (i = 0; i < 16; i = i + 1) begin d_tdp.ram.mem[i] = 0; d_sdp.mem[i] = 0; d_reg.mem[i] = 0; d_spe.mem[i] = 0; end
	d_sdp.q = 0; d_reg.q = 0; d_spe.rd = 0;
	repeat (400000) begin
		@(negedge clk);
		wa = $urandom; wb = $urandom; ea = $urandom; eb = ($urandom % 3) == 0; aa = $urandom; ab = $urandom; da = $urandom; db = $urandom;
		if ($urandom % 2) ab = aa;
		@(posedge clk); #5; n = n + 1;
		if ((!bad_ta && t0a !== t1a) || (!bad_tb && t0b !== t1b)) nt = nt + 1;
		if (!bad_s && s0 !== s1) ns = ns + 1;
		if (!bad_v && v0 !== v1) nv = nv + 1;
		if (p0 !== p1) np = np + 1;
		if (!bad_r && r0 !== r1) nr = nr + 1;
		if (!eb) hb = hb + 1;
		if (!ea) hp = hp + 1;
	end
	$display("%s pacman_ram: %0d cycles; differ: program RAM %0d, line buffer %0d, registers %0d, one port %0d, ROM %0d (%0d held on port B, %0d held on one port)",
		(nt + ns + nv + np + nr == 0 && hb > 1000 && hp > 1000) ? "PASS" : "FAIL", n, nt, ns, nv, np, nr, hb, hp);
	$finish;
end
endmodule
