// SPDX-License-Identifier: GPL-3.0-or-later
// galaga_ram_a5 and the ROMs' a5_dpram_difclk beside the DE10's altsyncram (galaga_dpram_model), clocked as galaga.vhd clocks
// them: the RAMs' port A on the falling edge of clock_18, port B on the rising edge; the ROMs' the other way round.
// Every port signal changes after a rising edge. Each q is compared just before the next rising edge, where it is read.
`timescale 1ns/1ps
module galaga_ram_tb;
reg clk = 0; always #27.778 clk = ~clk;
wire clk_n = ~clk;
reg wa = 0, wb = 0; reg [3:0] aa = 0, ab = 0; reg [7:0] da = 0, db = 0;
wire [7:0] qa0, qb0, qa1, qb1, r0, r1;
galaga_dpram_model #(.AW(4)) de10(.address_a(aa), .address_b(ab), .clock_a(clk_n), .clock_b(clk), .enable_a(1'b1), .enable_b(1'b1),
	.wren_a(wa), .wren_b(wb), .data_a(da), .data_b(db), .q_a(qa0), .q_b(qb0));
galaga_ram_a5 #(.AW(4), .DW(8)) dut(.clock_a(clk_n), .wren_a(wa), .address_a(aa), .data_a(da), .q_a(qa1),
	.clock_b(clk), .wren_b(wb), .address_b(ab), .data_b(db), .q_b(qb1));
// a ROM: written by the download on the rising edge, read on the falling edge
galaga_dpram_model #(.AW(4)) rom0(.address_a(aa), .address_b(ab), .clock_a(clk), .clock_b(clk_n), .enable_a(1'b1), .enable_b(1'b1),
	.wren_a(wa), .wren_b(1'b0), .data_a(da), .data_b(8'd0), .q_a(), .q_b(r0));
a5_dpram_difclk #(.addr_width_a(4), .data_width_a(8), .addr_width_b(4), .data_width_b(8)) rom1(.clock0(clk), .address_a(aa), .data_a(da),
	.enable_a(1'b1), .wren_a(wa), .q_a(), .cs_a(1'b1), .clock1(clk_n), .address_b(ab), .data_b(8'd0), .enable_b(1'b1), .wren_b(1'b0),
	.q_b(r1), .cs_b(1'b1));

// M20K gives nothing defined to one port reading the word the other writes on the same edge; a simulator gives the old byte.
// Here such a read gets a random byte, so galaga_ram_a5 must not use it.
reg bad_a = 0, bad_b = 0;
always @(posedge clk_n) begin
	bad_a = dut.ram.wren_b && !dut.ram.wren_a && dut.ram.address_a == dut.ram.address_b;
	bad_b = dut.ram.wren_a && !dut.ram.wren_b && dut.ram.address_a == dut.ram.address_b;
	#1; if (bad_a) dut.ram.q_a = $urandom; if (bad_b) dut.ram.q_b = $urandom;
end

// The one read that may differ: port B reads, port A writes that word on the same falling edge, and port B did not read it the cycle
// before (or port A wrote it then too). The DE10 gives the byte of before the write; here it is port B's previous answer.
reg p_wa = 0, p_wb = 0, pp_wa = 0; reg [3:0] p_aa = 0, p_ab = 0, pp_aa = 0, pp_ab = 0; reg pp_wb = 0;
integer i, n = 0, na = 0, nb = 0, nr = 0, free = 0, coll_a = 0, coll_w = 0, coll_h = 0;
initial begin
	for (i = 0; i < 16; i = i + 1) dut.ram.mem[i] = 0;
	repeat (400000) begin
		@(posedge clk); #2;
		pp_wa = p_wa; pp_aa = p_aa; pp_ab = p_ab; pp_wb = p_wb; p_wa = wa; p_aa = aa; p_ab = ab; p_wb = wb;
		wa = $urandom % 2; wb = ($urandom % 4) == 0; da = $urandom; db = $urandom;
		aa = $urandom % ((n % 1000 < 500) ? 16 : 3);
		if ($urandom % 3) ab = $urandom % ((n % 1000 < 500) ? 16 : 3);
		#50;      // just before the next rising edge
		n = n + 1;
		if (n > 3) begin
			if (qa0 !== qa1) na = na + 1;
			// q_b here answers what port B asked before the last rising edge (p_*), at the falling edge since
			if (!p_wb && wa && aa == p_ab && !(p_ab == pp_ab && !pp_wb && !(p_wa && p_aa == p_ab))) free = free + 1;
			else if (qb0 !== qb1) nb = nb + 1;
			if (r0 !== r1 && !(p_wa && p_aa == ab)) nr = nr + 1;
			if (p_wb && wa && aa == p_ab) coll_w = coll_w + 1;
			if (p_wb && aa == p_ab && !wa) coll_a = coll_a + 1;
			if (!p_wb && wa && aa == p_ab && p_ab == pp_ab && !pp_wb) coll_h = coll_h + 1;
		end
	end
	$display("%s galaga_ram: %0d cycles, q_a %0d differ, q_b %0d differ (%0d reads with no defined match), ROM %0d differ; %0d A-reads of a B write, %0d double writes, %0d B reads of a held word under an A write",
		(na == 0 && nb == 0 && nr == 0 && coll_a > 1000 && coll_w > 1000 && coll_h > 1000) ? "PASS" : "FAIL", n, na, nb, free, nr, coll_a, coll_w, coll_h);
	$finish;
end
endmodule
