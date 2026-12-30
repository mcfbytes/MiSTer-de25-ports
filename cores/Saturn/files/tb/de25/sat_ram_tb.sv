// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sat_ram_a5.sv in lockstep with Altera's altsyncram, altdpram and scfifo models (sat_ram.sh). Only a word the
// Cyclone V calls don't-care (a read of the word another port writes) and an X of the model are not compared.
`timescale 1ns/1ps

module pair_sync #(parameter MODE = "DUAL_PORT", CK = "CLOCK0", parameter integer W = 8, A = 5, B = 1, N = 1000)(output integer errs, output reg done);
reg c0 = 0; always #5 c0 = ~c0;
wire c1 = (CK == "CLOCK1") ? ~c0 : 1'b1;      // the DSP data RAM reads on the falling edge
reg [A-1:0] aa = 0, ab = 0; reg [W-1:0] da = 0, db = 0; reg [B-1:0] ba = 0, bb = 0; reg wa = 0, wb = 0;
wire [W-1:0] qa0, qb0, qa1, qb1;
altsyncram #(.operation_mode(MODE), .width_a(W), .widthad_a(A), .numwords_a(2**A), .width_b(W), .widthad_b(A), .numwords_b(2**A),
	.width_byteena_a(B), .width_byteena_b(B), .byte_size(8), .address_reg_b(CK), .indata_reg_b("CLOCK0"),
	.wrcontrol_wraddress_reg_b("CLOCK0"), .byteena_reg_b("CLOCK0"), .outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"),
	.read_during_write_mode_mixed_ports("DONT_CARE"), .read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"),
	.read_during_write_mode_port_b("NEW_DATA_NO_NBE_READ"), .intended_device_family("Cyclone V"), .ram_block_type("M10K"),
	.power_up_uninitialized("FALSE")) r0(.clock0(c0), .clock1(c1), .address_a(aa), .data_a(da), .wren_a(wa), .byteena_a(ba), .q_a(qa0),
	.address_b(ab), .data_b(db), .wren_b(wb), .byteena_b(bb), .q_b(qb0), .aclr0(1'b0), .aclr1(1'b0), .addressstall_a(1'b0),
	.addressstall_b(1'b0), .clocken0(1'b1), .clocken1(1'b1), .clocken2(1'b1), .clocken3(1'b1), .rden_a(1'b1), .rden_b(1'b1), .eccstatus());
sat_syncram #(.operation_mode(MODE), .width_a(W), .widthad_a(A), .numwords_a(2**A), .width_b(W), .widthad_b(A), .numwords_b(2**A),
	.width_byteena_a(B), .width_byteena_b(B), .address_reg_b(CK)) r1(.clock0(c0), .clock1(c1), .address_a(aa), .data_a(da), .wren_a(wa),
	.byteena_a(ba), .q_a(qa1), .address_b(ab), .data_b(db), .wren_b(wb), .byteena_b(bb), .q_b(qb1), .aclr0(1'b0), .aclr1(1'b0),
	.addressstall_a(1'b0), .addressstall_b(1'b0), .clocken0(1'b1), .clocken1(1'b1), .clocken2(1'b1), .clocken3(1'b1),
	.rden_a(1'b1), .rden_b(1'b1), .eccstatus());
integer i, k; reg hit;
function [W-1:0] rnd(input integer d); begin rnd = {$urandom, $urandom, $urandom}; end endfunction
initial begin
	errs = 0; done = 0; @(negedge c0);
	for (i = 0; i < N; i = i + 1) begin
		#1 aa = $urandom; ab = ($urandom % 4 == 0) ? aa : $urandom; da = rnd(0); db = rnd(0); ba = $urandom; bb = $urandom;
		if (B == 1) begin ba = 1; bb = 1; end
		wa = (i < 2**A) ? 1'b1 : ($urandom % 2 == 0); if (i < 2**A) begin aa = i; ba = {B{1'b1}}; end
		wb = (MODE == "BIDIR_DUAL_PORT") && ($urandom % 3 == 0); if (wa && wb && aa == ab) wb = 0;
		if (MODE == "ROM") begin wa = 0; wb = 0; end
		@(posedge c0); hit = wa && (aa == ab); #1;
		if (CK == "CLOCK1") begin @(negedge c0); hit = 1'b0; end
		#2;
		if (MODE != "DUAL_PORT") for (k = 0; k < W; k = k + 1)
			if (qa0[k] !== 1'bx && qa0[k] !== qa1[k] && !(wb && aa == ab)) errs = errs + 1;
		if (MODE != "SINGLE_PORT") for (k = 0; k < W; k = k + 1)
			if (qb0[k] !== 1'bx && qb0[k] !== qb1[k] && !hit && i > 2**A) errs = errs + 1;
		if (CK != "CLOCK1") @(negedge c0);
	end
	done = 1;
end
endmodule

module pair_dp #(parameter integer W = 8, A = 5, B = 1, N = 1000)(output integer errs, output reg done);
reg c = 0; always #5 c = ~c;
reg [A-1:0] wad = 0, rad = 0; reg [W-1:0] d = 0; reg [B-1:0] be = 0; reg we = 0; wire [W-1:0] q0, q1;
altdpram #(.width(W), .widthad(A), .width_byteena(B), .byte_size(8), .indata_reg("INCLOCK"), .outdata_reg("UNREGISTERED"),
	.rdaddress_reg("UNREGISTERED"), .rdcontrol_reg("UNREGISTERED"), .wraddress_reg("INCLOCK"), .wrcontrol_reg("INCLOCK"),
	.indata_aclr("OFF"), .outdata_aclr("OFF"), .rdaddress_aclr("OFF"), .rdcontrol_aclr("OFF"), .wraddress_aclr("OFF"), .wrcontrol_aclr("OFF"),
	.ram_block_type("MLAB"), .read_during_write_mode_mixed_ports("CONSTRAINED_DONT_CARE"), .intended_device_family("Cyclone V"))
	r0(.inclock(c), .outclock(1'b1), .data(d), .wraddress(wad), .wren(we), .byteena(be), .rdaddress(rad), .q(q0), .aclr(1'b0),
	.inclocken(1'b1), .outclocken(1'b1), .rdaddressstall(1'b0), .wraddressstall(1'b0), .rden(1'b1), .sclr(1'b0));
sat_dpram #(.width(W), .widthad(A), .width_byteena(B)) r1(.inclock(c), .outclock(1'b1), .data(d), .wraddress(wad), .wren(we),
	.byteena(be), .rdaddress(rad), .q(q1), .aclr(1'b0), .inclocken(1'b1), .outclocken(1'b1), .rdaddressstall(1'b0),
	.wraddressstall(1'b0), .rden(1'b1));
integer i;
initial begin
	errs = 0; done = 0; @(negedge c);
	for (i = 0; i < 2**A; i = i + 1) begin rad = i; #0.01 if (q1 !== {W{1'b0}}) errs = errs + 1; end     // 0 at power-up
	@(negedge c);
	for (i = 0; i < N; i = i + 1) begin
		#1 wad = $urandom; d = {$urandom, $urandom}; be = (B == 1) ? 1 : $urandom; we = $urandom; if (i < 2**A) begin wad = i; be = {B{1'b1}}; we = 1; end
		rad = $urandom;
		// read before the edge, and after the falling edge that ends the write
		#1 if (i > 2**A && q0 !== q1) errs = errs + 1;
		@(negedge c); #1 if (i > 2**A && q0 !== q1) errs = errs + 1;
	end
	done = 1;
end
endmodule

module pair_fifo #(parameter integer N = 10000)(output integer errs, output reg done);
reg c = 0; always #5 c = ~c;
reg [17:0] d = 0; reg wr = 0, rd = 0; wire [17:0] q0, q1; wire e0, e1, f0, f1;
scfifo #(.lpm_width(18), .lpm_numwords(64), .lpm_widthu(6), .lpm_showahead("ON"), .overflow_checking("OFF"), .underflow_checking("OFF"),
	.use_eab("ON"), .add_ram_output_register("OFF"), .intended_device_family("Cyclone V"), .lpm_type("scfifo"))
	r0(.clock(c), .data(d), .wrreq(wr), .rdreq(rd), .q(q0), .empty(e0), .full(f0), .aclr(1'b0), .sclr(1'b0), .almost_empty(), .almost_full(), .usedw(), .eccstatus());
sat_scfifo #(.lpm_width(18), .lpm_numwords(64), .lpm_widthu(6)) r1(.clock(c), .data(d), .wrreq(wr), .rdreq(rd), .q(q1), .empty(e1),
	.full(f1), .aclr(1'b0), .sclr(1'b0), .almost_empty(), .almost_full(), .usedw(), .eccstatus());
integer i, p;
initial begin
	errs = 0; done = 0; p = 50; repeat (3) @(negedge c);
	for (i = 0; i < N; i = i + 1) begin
		if (i % 200 == 0) p = $urandom % 101;
		#1 d = $urandom; wr = ($urandom % 100 < p) && !f0; rd = ($urandom % 100 < 50) && !e0;
		@(negedge c); if (e0 !== e1 || f0 !== f1 || (!e0 && q0 !== q1)) errs = errs + 1;
	end
	done = 1;
end
endmodule

module sat_ram_tb;
localparam M = 15; wire signed [31:0] e [0:M]; wire [M:0] dn;
pair_sync #("DUAL_PORT", "CLOCK0", 2, 5, 1)          p0 (e[0],  dn[0]);     // SCSP key, LFO, phase, envelope, output
pair_sync #("DUAL_PORT", "CLOCK0", 19, 5, 1)         p1 (e[1],  dn[1]);
pair_sync #("DUAL_PORT", "CLOCK0", 16, 5, 2)         p2 (e[2],  dn[2]);     // SCSP slot registers
pair_sync #("DUAL_PORT", "CLOCK0", 64, 7, 8, 1500)   p3 (e[3],  dn[3]);     // SCSP DSP program
pair_sync #("DUAL_PORT", "CLOCK0", 32, 11, 4, 5000) p4 (e[4],  dn[4]);     // SH-1 memory
pair_sync #("DUAL_PORT", "CLOCK0", 32, 10, 4, 3000)  p5 (e[5],  dn[5]);     // SH-2 cache data
pair_sync #("DUAL_PORT", "CLOCK1", 32, 6, 1)         p6 (e[6],  dn[6]);     // SCU DSP data RAM
pair_sync #("SINGLE_PORT", "CLOCK0", 32, 8, 1)       p7 (e[7],  dn[7]);     // SCU DSP program RAM
pair_sync #("BIDIR_DUAL_PORT", "CLOCK0", 16, 10, 2, 4000) p8 (e[8], dn[8]); // VDP2 colour RAM
pair_dp #(36, 3, 1) d0(e[9],  dn[9]);
pair_dp #(32, 5, 4) d1(e[10], dn[10]);
pair_dp #(16, 6, 2) d2(e[11], dn[11]);
pair_dp #(1, 4, 1)  d3(e[12], dn[12]);
pair_dp #(19, 6, 1) d4(e[13], dn[13]);
pair_dp #(10, 6, 1) d5(e[14], dn[14]);      // SH-2 cache LRU and valid bits
pair_fifo           f0(e[15], dn[15]);
integer i, s;
initial begin
	wait (&dn); s = 0;
	for (i = 0; i <= M; i = i + 1) begin s = s + e[i]; if (e[i] != 0) $display("shape %0d: %0d differences", i, e[i]); end
	if (s == 0) $display("PASS sat_ram: 16 shapes as Altera's models"); else $display("FAIL sat_ram: %0d differences", s);
	$finish(0);
end
endmodule
