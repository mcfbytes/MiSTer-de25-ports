// SPDX-License-Identifier: GPL-3.0-or-later
// laser_ram.sh: this core's RAM modules against upstream's, clock by clock, with random traffic on a few addresses so that
// writes and reads meet. up_* are rtl/spram.sv, dpram.sv and sprom.v renamed. The planted fault drops spram's own-data register.
`timescale 1ns/1ps
module tb;
reg clk = 0;
always #5 clk = ~clk;
integer n, fails = 0;
task check(input [7:0] a, input [7:0] b, input [63:0] what);
	if (a !== b) begin
		fails = fails + 1;
		if (fails < 10) $display("  %0s at %0t: %h, upstream %h", what, $time, a, b);
	end
endtask

// ---- spram, dpram
reg  [12:0] aa = 0, ab = 0;
reg   [7:0] d = 0;
reg         we = 0;
wire  [7:0] sq, usq, da, uda, db, udb;
spram    #(.addr_width_g(13), .data_width_g(8)) s (.address(aa), .clken(1'b1), .clock(clk), .data(d), .wren(we), .q(sq));
up_spram #(.addr_width_g(13), .data_width_g(8)) us(.address(aa), .clken(1'b1), .clock(clk), .data(d), .wren(we), .q(usq));
dpram    #(.addr_width_g(13), .data_width_g(8)) v (.clk_a_i(clk), .en_a_i(1'b1), .we_i(we), .addr_a_i(aa), .data_a_i(d),
	.data_a_o(da), .clk_b_i(clk), .addr_b_i(ab), .data_b_o(db));
up_dpram #(.addr_width_g(13), .data_width_g(8)) uv(.clk_a_i(clk), .en_a_i(1'b1), .we_i(we), .addr_a_i(aa), .data_a_i(d),
	.data_a_o(uda), .clk_b_i(clk), .addr_b_i(ab), .data_b_o(udb));
// ---- the BASIC ROM: contents, then a download; a read of the word being written is not compared
reg  [13:0] ra = 0, wa = 0, ra_q = 0;
reg         rw = 0, same = 0;
wire  [7:0] rq, urq;
sprom_wr    #(.init_file("rtl/roms/sysrom.hex"), .widthad_a(14), .width_a(8)) r (.clock(clk), .address(ra), .q(rq),
	.wr(rw), .wr_address(wa), .wr_data(d));
up_sprom_wr #(.init_file("rtl/roms/sysrom.hex"), .widthad_a(14), .width_a(8)) ur(.clock(clk), .address(ra), .q(urq),
	.wr(rw), .wr_address(wa), .wr_data(d));
// ---- the sector RAM against one array; a read of the word the other port writes is not compared
reg  [17:0] fa = 0, fb = 0;
reg   [7:0] fd = 0, fe = 0, mfa = 0, mfb = 0;
reg         fwa = 0, fwb = 0, hit = 0;
wire  [7:0] fqa, fqb;
reg   [7:0] m [0:163839];
vz_sector_ram f (.clock(clk), .address_a(fa), .data_a(fd), .wren_a(fwa), .q_a(fqa), .address_b(fb), .data_b(fe), .wren_b(fwb), .q_b(fqb));
always @(posedge clk) begin
	if (fwa) m[fa] <= fd;
	if (fwb) m[fb] <= fe;
	mfa <= fwa ? fd : m[fa];
	mfb <= fwb ? fe : m[fb];
	hit <= fa == fb && (fwa || fwb);
	same <= rw && ra == wa;
end

function [17:0] pick(input integer x);           // near 0, 131071/131072 and the last sector
	case ($urandom % 3)
		0: pick = $urandom % 16;
		1: pick = 131064 + $urandom % 16;
		default: pick = 163824 + $urandom % 16;
	endcase
endfunction

initial begin
	// equal contents first: every address of the small RAMs, and the sector RAM's test addresses
	for (n = 0; n < 8192; n = n + 1) begin @(negedge clk); we = 1; aa = n; ab = n; d = $urandom; end
	we = 0;
	for (n = 0; n < 48; n = n + 1) begin
		@(negedge clk); fwa = 1; fa = n < 16 ? n : n < 32 ? 131064 + n - 16 : 163824 + n - 32; fb = 0; fd = $urandom;
	end
	fwa = 0;
	repeat (3) @(negedge clk);
	for (n = 0; n < 200000; n = n + 1) begin
		@(negedge clk);
		if (n > 0) begin
			check(sq, usq, "spram"); check(da, uda, "vram A"); check(db, udb, "vram B");
			if (!same) check(rq, urq, "rom");
			if (!hit) begin check(fqa, mfa, "sector A"); check(fqb, mfb, "sector B"); end
		end
		aa = $urandom % 8; ab = $urandom % 8; d = $urandom; we = $urandom;
		ra = n < 16384 ? n : $urandom; wa = $urandom; rw = n > 16384 && ($urandom % 4 == 0);
		if (n % 5 == 0) ra = wa;
		fa = pick(0); fb = pick(0); fd = $urandom; fe = $urandom; fwa = $urandom; fwb = $urandom;
		if (fa == fb && fwa) fwb = 0;            // the core never writes one byte from both ports
	end
	if (fails) $display("FAIL %0d differences", fails); else $display("DONE 200000 clocks, no difference");
	$finish;
end
endmodule
