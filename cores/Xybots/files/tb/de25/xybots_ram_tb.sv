// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/xybots_ram.sh: xybots_dpram_be and xybots_eeprom_2804 in their DE25 form (1) beside the DE10 text (0), random traffic on both.
// The one wanted difference: the save file's reader gets its byte one clock later.
`timescale 1ns/1ps
module xybots_ram_tb;
reg clk = 0; always #5 clk = ~clk;
integer s = 11, wrong = 0, reads = 0, hits = 0, erased = 0, writes = 0, i;
task fail(input [8*40:1] w); begin wrong = wrong + 1; if (wrong < 12) $display("FAIL %0s at %0t", w, $time); end endtask
reg on = 0;
reg [6:0] aa = 0, ba = 0; reg [15:0] ad = 0; reg wh = 0, wl = 0; wire [15:0] a1, a0, b1, b0;
xybots_dpram_be      #(.AW(7)) r1(.clk(clk), .a_addr(aa), .a_din(ad), .a_we_hi(wh), .a_we_lo(wl), .a_dout(a1), .b_addr(ba), .b_dout(b1));
xybots_dpram_be_de10 #(.AW(7)) r0(.clk(clk), .a_addr(aa), .a_din(ad), .a_we_hi(wh), .a_we_lo(wl), .a_dout(a0), .b_addr(ba), .b_dout(b0));

reg init = 1, rst = 0, paused = 0, unlock = 0, low = 0, cwe = 0, lwe = 0; reg [8:0] ca = 0, la = 0, da = 0; reg [7:0] cd = 0, ld = 0;
wire [7:0] c1, c0, d1, d0; wire u1, u0, o1, o0, k1, k0, w1, w0; reg [7:0] d0_q;
`define EE(n) .clk(clk), .init_reset(init), .reset(rst), .paused(paused), .unlock(unlock), .low_write(low), .cpu_we(cwe), .cpu_addr(ca), .cpu_wdata(cd), \
	.cpu_rdata(c``n), .busy(u``n), .oe_n(o``n), .unlocked(k``n), .write_accepted(w``n), .load_we(lwe), .load_addr(la), .load_data(ld), .dump_addr(da), .dump_data(d``n)
xybots_eeprom_2804      #(.CLK_HZ(57272727), .WRITE_CYCLES(40)) e1(`EE(1));
xybots_eeprom_2804_de10 #(.CLK_HZ(57272727), .WRITE_CYCLES(40)) e0(`EE(0));
always @(posedge clk) d0_q <= d0;
always @(negedge clk) if (on) begin
	if (^{a0, b0} !== 1'bx) reads = reads + 1;
	if (a1 !== a0 || b1 !== b0) fail("a word of the two-port RAM");
	if ((wh || wl) && aa == ba) hits = hits + 1;
	if ({c1, u1, o1, k1, w1} !== {c0, u0, o0, k0, w0}) fail("the EEPROM on the CPU's side");
	if (d1 !== d0_q) fail("the EEPROM's save file");
	if (w1) writes = writes + 1;
end
task all(input [8*40:1] w); begin
	unlock = 0; low = 0; cwe = 0; lwe = 0;
	for (i = 0; i < 512; i = i + 1) begin @(negedge clk) da = i; ca = i; if (i > 1 && d0_q == 8'hFF) erased = erased + 1; end
	repeat (3) @(negedge clk);
end endtask
initial begin
	for (i = 0; i < 512; i = i + 1) e0.mem[i] = 0;
	for (i = 0; i < 128; i = i + 1) begin r0.mem_hi[i] = 0; r0.mem_lo[i] = 0; end
	init = 0; force e0.programmed = 0; force e1.programmed = 0; repeat (5) @(negedge clk); init = 1; repeat (5) @(negedge clk); release e0.programmed; release e1.programmed;
	repeat (5) @(negedge clk); on = 1; init = 0;
	repeat (600) @(negedge clk); erased = 0; all("erased"); if (erased < 500) fail("no erase at the start");
	init = 1; for (i = 0; i < 512; i = i + 1) begin @(negedge clk) lwe = 1; la = i; ld = i * 7 + 3; end @(negedge clk) lwe = 0;
	repeat (4) @(negedge clk); init = 0; all("loaded");
	for (i = 0; i < 200000; i = i + 1) begin
		@(negedge clk);
		aa = $random(s); ba = ($random(s) & 1) ? aa : $random(s); ad = $random(s); {wh, wl} = $random(s);
		unlock = ($random(s) & 7) == 0; cwe = ($random(s) & 7) == 0; low = cwe | (($random(s) & 63) == 0); ca = ($random(s) & 1) ? ca : $random(s) & 9'h01F;
		cd = $random(s); da = ($random(s) & 1) ? ca : $random(s); paused = ($random(s) & 63) == 0 ? ~paused : paused; rst = ($random(s) & 255) == 0;
		lwe = ($random(s) & 127) == 0; la = $random(s); ld = ($random(s) & 1) ? 0 : $random(s); init = ($random(s) & 2047) == 0 ? 1'b1 : init && (($random(s) & 7) != 0);
	end
	init = 0; unlock = 0; cwe = 0; low = 0; lwe = 0; rst = 0; paused = 0; repeat (3) @(negedge clk);
	init = 1; repeat (3) @(negedge clk); for (i = 0; i < 512; i = i + 1) begin @(negedge clk) lwe = 1; la = i; ld = 0; end @(negedge clk) lwe = 0;   // an empty save file: erased again
	repeat (3) @(negedge clk); init = 0;
	repeat (100) @(negedge clk); la = 5; ld = 8'h55; lwe = 1; @(negedge clk) lwe = 0;
	repeat (600) @(negedge clk); all("end");
	$display("%0d reads, %0d of a word being written, %0d bytes programmed", reads, hits, writes);
	if (wrong == 0 && hits > 10000 && writes > 200) $display("PASS xybots_ram"); else $display("FAIL xybots_ram: %0d wrong", wrong);
	$finish;
end
endmodule
