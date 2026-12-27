// SPDX-License-Identifier: GPL-3.0-or-later
// The core's RAM and FIFO forms on the DE25-Nano against reference models written from upstream's text, port by port:
// vdcram, iecdrv_rom's read side, iecdrv_trackmem, iecdrv_mem, fdc1772_dpram, c128_fifo and opl3_fifo.
`timescale 1ps/1ps
module c128_ram_tb;
parameter integer N = 200000, SEED = 1, TV = 15625, T48 = 21146;
reg clk = 0;    always #15859 clk = ~clk;       // clk_sys
reg clk_vdc = 0; initial begin #777; forever #15625 clk_vdc = ~clk_vdc; end
reg clk_vid = 0; initial begin #3123; forever #(TV / 2) clk_vid = ~clk_vid; end
reg clk48 = 0;   initial begin #4321; forever #(T48 / 2) clk48 = ~clk48; end
integer bad = 0, s0 = SEED, s1 = SEED + 1, s2 = SEED + 2, s3 = SEED + 3, s4 = SEED + 4, s5 = SEED + 5, s6 = SEED + 6;
task automatic fail(input string s); begin
	bad = bad + 1; if (bad <= 8) $display("BENCH %s at %0t ps", s, $time);
end endtask
`define R(s, n) ($unsigned($random(s)) % (n))

// ---- vdcram: rd and we never together; without rd the output keeps the last read, writes included
reg v_rd = 0, v_we = 0; reg [15:0] v_a = 0; reg [7:0] v_d = 0; wire [7:0] v_q;
vdcram vram(.clk(clk_vdc), .rd(v_rd), .we(v_we), .addr(v_a), .dai(v_d), .dao(v_q));
reg [7:0] v_m [0:65535]; reg [7:0] v_w = 0; reg v_ok = 0; integer k, n_hold = 0, n_vdc = 0;
integer y; initial for (y = 0; y < 65536; y = y + 1) v_m[y] = 0;
always @(posedge clk_vdc) begin
	if (v_ok && v_q !== v_w) fail($sformatf("vdcram %h, wanted %h", v_q, v_w));
	if (v_rd) begin v_w = v_m[v_a]; v_ok = 1; n_vdc = n_vdc + 1; end else if (v_ok) n_hold = n_hold + 1;
	if (v_we) v_m[v_a] = v_d;
	k = `R(s0, 4); v_rd <= k == 0; v_we <= k == 1; v_a <= {8'h12, 3'b0, 5'(`R(s0, 32))}; v_d <= $random(s0);
end

// ---- iecdrv_rom: filled over its loader, then read; the reference is the altsyncram's rden_b and two registers
reg r_rst = 1, r_wr = 0; reg [14:0] r_a = 0; reg [7:0] r_d = 0; wire [7:0] r_q; wire r_req, r_val; wire [14:0] r_ad;
reg [3:0] r_bank = 0;
iecdrv_rom rom(.clk_sys(clk), .clk(clk), .reset(r_rst), .rom_loading(1'b0), .empty8k(), .rom_valid(r_val), .rom_bank(r_bank),
	.mem_a(r_a), .rom_do(r_q), .rom_req(r_req), .rom_addr(r_ad), .rom_wr(r_wr), .rom_data(r_d));
reg [7:0] r_m [0:32767]; reg [7:0] r_1 = 0, r_2 = 0; reg [1:0] r_ok = 0; integer n_rom = 0, n_load = 0;
initial #400000 r_rst = 0;
always @(posedge clk) begin
	if (r_ok[1] && r_q !== r_2) fail($sformatf("iecdrv_rom %h, wanted %h", r_q, r_2));
	r_2 = r_1; r_ok[1] = r_ok[0];
	if (!r_rst && r_val) begin r_1 = r_m[r_a]; r_ok[0] = 1; n_rom = n_rom + 1; end
	if (r_wr && r_req) begin r_m[r_ad] = r_d; n_load = n_load + 1; end
	r_wr <= 1'b1; r_d <= $random(s1); r_a <= $random(s1);
	if (n_rom % 1000 == 999) r_rst <= `R(s1, 8) == 0; else if (r_rst && $time > 400000) r_rst <= 0;
end

// ---- the two-port forms: two clocks, one clock; a byte both ports touch at once is not compared
reg [4:0] t_aa = 0, t_ab = 1; reg [7:0] t_da = 0, t_db = 0; reg t_wa = 0, t_wb = 0;
wire [7:0] t_qa, t_qb, d_qa, d_qb, m_qb;
iecdrv_trackmem #(.ADDRWIDTH(5), .WORDS(32)) tmem(.clock_a(clk), .address_a(t_aa), .data_a(t_da), .wren_a(t_wa), .q_a(t_qa),
	.clock_b(clk), .address_b(t_ab), .data_b(t_db), .wren_b(t_wb), .q_b(t_qb));
fdc1772_dpram #(8, 5) dmem(.clock(clk), .address_a(t_aa), .data_a(t_da), .wren_a(t_wa), .q_a(d_qa),
	.address_b(t_ab), .data_b(t_db), .wren_b(t_wb), .q_b(d_qb));
iecdrv_mem #(8, 5) mmem(.clock_a(clk), .address_a(t_aa), .data_a(t_da), .wren_a(t_wa), .q_a(),
	.clock_b(clk), .address_b(t_ab), .data_b(8'd0), .wren_b(1'b0), .q_b(m_qb));
reg [7:0] t_m [0:31], w_m [0:31]; reg [7:0] a1 = 0, b1 = 0, a2 = 0, b2 = 0, m2 = 0; reg [2:0] t_ok = 0; reg c1 = 1, c2 = 1, m_c = 1;
reg [4:0] w_aa = 0, w_ab = 0; reg w_wa = 0; integer n_tp = 0;
// an M20K without contents starts at 0; z, as vdcram's block has k in use at the same time
integer z; initial for (z = 0; z < 32; z = z + 1) begin t_m[z] = 0; w_m[z] = 0; tmem.ram.mem[z] = 0; dmem.ram.mem[z] = 0; end
always @(posedge clk) begin
	if (t_ok[2]) begin
		n_tp = n_tp + 1;
		if (!c1 && (d_qa !== a1 || d_qb !== b1)) fail($sformatf("fdc1772_dpram %h %h, wanted %h %h", d_qa, d_qb, a1, b1));
		if (!c2 && (t_qa !== a2 || t_qb !== b2)) fail($sformatf("iecdrv_trackmem %h %h, wanted %h %h", t_qa, t_qb, a2, b2));
		if (!m_c && m_qb !== m2) fail($sformatf("iecdrv_mem %h, wanted %h", m_qb, m2));
	end
	t_ok = {t_ok[1:0], 1'b1};
	a2 = a1; b2 = b1; c2 = c1;
	a1 = t_wa ? t_da : t_m[t_aa]; b1 = t_wb ? t_db : t_m[t_ab]; c1 = t_aa == t_ab && (t_wa || t_wb);
	if (t_wa) t_m[t_aa] = t_da;
	if (t_wb) t_m[t_ab] = t_db;
	// iecdrv_mem: the address and the enable of the clock before, the data of this one
	m2 = w_m[w_ab]; m_c = w_wa && w_aa == w_ab;
	if (w_wa) w_m[w_aa] = t_da;
	{w_aa, w_ab, w_wa} = {t_aa, t_ab, t_wa};
	t_aa <= $random(s2); t_ab <= $random(s2); t_da <= $random(s2); t_db <= $random(s2);
	t_wa <= `R(s2, 3) == 0; t_wb <= `R(s2, 3) == 0;
end
// two writes to one byte at once have no defined winner: the bench never makes them
always @(negedge clk) if (t_wa && t_wb && t_aa == t_ab) t_wb = 0;

// ---- the VDC pixel FIFO, clk_vdc to CLK_VIDEO, filled to the top now and then, and reset once
reg f_rst = 1; reg [79:0] f_d = 0; reg f_w = 0, f_r = 0; wire [79:0] f_q; wire f_e, f_f;
c128_fifo #(.W(80), .A(8)) fifo(.aclr(f_rst), .wrclk(clk_vdc), .wrreq(f_w), .data(f_d), .wrfull(f_f),
	.rdclk(clk_vid), .rdreq(f_r), .q(f_q), .rdempty(f_e));
reg [79:0] fq[$], fw; integer n_f = 0, n_full = 0, f_slow = 0;
initial begin #900000 f_rst = 0; #300000000 f_rst = 1; #1000000 fq.delete(); f_rst = 0; end
always @(posedge clk_vdc) begin
	if (f_w && !f_f && !f_rst && !fifo.rst_lwx) fq.push_back(f_d);
	if (f_f) n_full = n_full + 1;
	if (f_f && fq.size() < 250) fail($sformatf("c128_fifo is full with %0d words", fq.size()));
	if (fq.size() > 256) fail("c128_fifo took a word when full");
	f_d <= {$random(s3), $random(s3), $random(s3)}; f_w <= !f_rst && `R(s3, 3) == 0;
end
always @(posedge clk_vid) begin
	if (f_r && !f_e && !f_rst && !fifo.rst_r) begin
		n_f = n_f + 1; if (n_f % 700 == 0) f_slow = !f_slow;
		if (fq.size() == 0) fail("c128_fifo gives a word it does not have");
		else begin fw = fq.pop_front(); if (f_q !== fw) fail($sformatf("c128_fifo %h, wanted %h", f_q, fw)); end
	end
	f_r <= `R(s4, f_slow ? 16 : 2) == 0;
end

// ---- the OPL program FIFO, clk_sys to clk48
reg [9:0] od = 0; reg ow = 0, orq = 0; wire [9:0] oq; wire oe; reg o_rst = 1; initial #900000 o_rst = 0;
opl3_fifo opl(.aclr(o_rst), .data(od), .rdclk(clk48), .rdreq(orq), .wrclk(clk), .wrreq(ow), .q(oq), .rdempty(oe));
reg [9:0] q2[$]; reg [9:0] w2; integer no = 0;
always @(posedge clk) if ($time > 2000000) begin
	if (ow) q2.push_back(od);
	od <= $random(s5); ow <= q2.size() < 900 && `R(s5, 4) == 0;
end
always @(posedge clk48) begin
	if (orq && !oe) begin
		no = no + 1;
		if (q2.size() == 0) fail("the OPL FIFO gives a word it does not have");
		else begin w2 = q2.pop_front(); if (oq !== w2) fail($sformatf("OPL word %h, wanted %h", oq, w2)); end
	end
	orq <= `R(s6, (no / 2000) % 2 ? 3 : 12) == 0;
end

initial begin
	repeat (N) @(posedge clk);
	if (bad == 0 && n_vdc > 1000 && n_hold > 1000 && n_load >= 32768 && n_rom > 1000 && n_tp > 1000 && n_f > 1000 && n_full > 10 && no > 1000)
		$display("PASS: vdcram %0d reads %0d holds, rom %0d, two-port %0d, pixels %0d (full %0d), OPL %0d", n_vdc, n_hold, n_rom, n_tp, n_f, n_full, no);
	else $display("FAIL: %0d bad; vdcram %0d reads %0d holds, rom %0d loaded %0d, two-port %0d, pixels %0d (full %0d), OPL %0d",
		bad, n_vdc, n_hold, n_rom, n_load, n_tp, n_f, n_full, no);
	$finish;
end
endmodule
