// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/jag_ram.sh's bench: each RAM of de25/rtl/jag_ram_a5.sv beside the DE10 text it replaces (ref_* modules, on
// Quartus's altsyncram model), the same random traffic on both, every output compared on every clock.
`timescale 1ns/1ps

// rtl/mem/bram.vhd's altsyncram settings, as Verilog
module ref_sp #(parameter AW = 8, DW = 8, INIT = "UNUSED") (input clk, input [AW-1:0] addr, input [DW-1:0] d, input we, output [DW-1:0] q);
altsyncram #(.clock_enable_input_a("BYPASS"), .clock_enable_output_a("BYPASS"), .intended_device_family("Cyclone V"),
	.lpm_type("altsyncram"), .numwords_a(2**AW), .operation_mode("SINGLE_PORT"), .outdata_aclr_a("NONE"),
	.outdata_reg_a("UNREGISTERED"), .power_up_uninitialized("FALSE"), .read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"),
	.init_file(INIT), .widthad_a(AW), .width_a(DW), .width_byteena_a(1)) m(.address_a(addr), .clock0(clk), .data_a(d),
	.wren_a(we), .q_a(q), .aclr0(1'b0), .aclr1(1'b0), .address_b(1'b1), .addressstall_a(1'b0), .addressstall_b(1'b0),
	.byteena_a(1'b1), .byteena_b(1'b1), .clock1(1'b1), .clocken0(1'b1), .clocken1(1'b1), .clocken2(1'b1), .clocken3(1'b1),
	.data_b(1'b1), .eccstatus(), .q_b(), .rden_a(1'b1), .rden_b(1'b1), .wren_b(1'b0));
endmodule

module ref_dp #(parameter AW = 8, DW = 8) (input clk, input [AW-1:0] aa, ab, input [DW-1:0] da, db, input wa, wb, output [DW-1:0] qa, qb);
altsyncram #(.address_reg_b("CLOCK1"), .clock_enable_input_a("NORMAL"), .clock_enable_input_b("NORMAL"),
	.clock_enable_output_a("BYPASS"), .clock_enable_output_b("BYPASS"), .indata_reg_b("CLOCK1"),
	.intended_device_family("Cyclone V"), .lpm_type("altsyncram"), .numwords_a(2**AW), .numwords_b(2**AW),
	.operation_mode("BIDIR_DUAL_PORT"), .outdata_aclr_a("NONE"), .outdata_aclr_b("NONE"), .outdata_reg_a("UNREGISTERED"),
	.outdata_reg_b("UNREGISTERED"), .power_up_uninitialized("FALSE"), .read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"),
	.read_during_write_mode_port_b("NEW_DATA_NO_NBE_READ"), .widthad_a(AW), .widthad_b(AW), .width_a(DW), .width_b(DW),
	.width_byteena_a(1), .width_byteena_b(1), .wrcontrol_wraddress_reg_b("CLOCK1")) m(.address_a(aa), .address_b(ab),
	.clock0(clk), .clock1(clk), .clocken0(1'b1), .clocken1(1'b1), .data_a(da), .data_b(db), .wren_a(wa), .wren_b(wb),
	.q_a(qa), .q_b(qb), .aclr0(1'b0), .aclr1(1'b0), .addressstall_a(1'b0), .addressstall_b(1'b0), .byteena_a(1'b1),
	.byteena_b(1'b1), .clocken2(1'b1), .clocken3(1'b1), .eccstatus(), .rden_a(1'b1), .rden_b(1'b1));
endmodule

module sp_pair #(parameter AW = 7, DW = 32, SEED = 1, HOT = 4) (input clk, input run, output reg [31:0] n = 0, bad = 0);
reg [AW-1:0] a = 0; reg [DW-1:0] d = 0; reg we = 0; integer s = SEED;
wire [DW-1:0] q0, q1;
ref_sp #(.AW(AW), .DW(DW)) r(.clk(clk), .addr(a), .d(d), .we(we), .q(q0));
spram  #(.addr_width(AW), .data_width(DW)) t(.clock(clk), .address(a), .data(d), .wren(we), .q(q1));
always @(negedge clk) if (run) begin
	if (n > 2) if (q0 !== q1) begin bad = bad + 1; if (bad < 4) $display("FAIL %m %0t: %h, DE10 %h", $time, q1, q0); end
	n = n + 1;
	a = ($random(s) & 1) ? $random(s) & (HOT-1) : $random(s); d = {$random(s), $random(s)}; we = $random(s);
end
endmodule

module rom_pair #(parameter AW = 9, DW = 16, MIF = "", HEX = "") (input clk, input run, output reg [31:0] n = 0, bad = 0);
reg [AW-1:0] a = 0;
wire [DW-1:0] q0, q1;
ref_sp   #(.AW(AW), .DW(DW), .INIT(MIF)) r(.clk(clk), .addr(a), .d({DW{1'b0}}), .we(1'b0), .q(q0));
spram_sz #(.addr_width(AW), .data_width(DW), .numwords(2**AW), .mem_init_file(HEX)) t(.clock(clk), .address(a), .q(q1));
always @(negedge clk) if (run) begin
	if (n > 2) if (q0 !== q1) begin bad = bad + 1; if (bad < 4) $display("FAIL %m %0t: %h, DE10 %h", $time, q1, q0); end
	n = n + 1; a = a + 1'b1;
end
endmodule

module dp_pair #(parameter AW = 11, DW = 8, SEED = 1) (input clk, input run, output reg [31:0] n = 0, bad = 0, dc = 0);
reg [AW-1:0] aa = 0, ab = 0; reg [DW-1:0] da = 0, db = 0; reg wa = 0, wb = 0, xa = 0, xb = 0; integer s = SEED;
wire [DW-1:0] a0, a1, b0, b1;
ref_dp #(.AW(AW), .DW(DW)) r(.clk(clk), .aa(aa), .ab(ab), .da(da), .db(db), .wa(wa), .wb(wb), .qa(a0), .qb(b0));
dpram  #(.addr_width(AW), .data_width(DW)) t(.clock(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(a1),
	.address_b(ab), .data_b(db), .wren_b(wb), .q_b(b1));
always @(negedge clk) if (run) begin
	// the word the other port wrote on that clock is undefined on the DE10: not compared, counted
	xa = wb && aa == ab && !wa; xb = wa && aa == ab && !wb;
	if (n > 2) begin
		if (xa || xb) dc = dc + 1;
		if ((!xa && a0 !== a1) || (!xb && b0 !== b1)) begin bad = bad + 1; if (bad < 4) $display("FAIL %m %0t: %h %h, DE10 %h %h", $time, a1, b1, a0, b0); end
	end
	n = n + 1;
	aa = ($random(s) & 1) ? $random(s) & 7 : $random(s); ab = ($random(s) & 1) ? $random(s) & 7 : $random(s);
	da = {$random(s), $random(s)}; db = {$random(s), $random(s)}; wa = $random(s); wb = $random(s);
	if (wa && wb && aa == ab) wb = 0;   // two writes to one word on one clock: undefined on the DE10
end
endmodule

module jag_ram_tb;
reg clk = 0, run = 0;
always #5 clk = ~clk;
integer N = 60000;
wire [31:0] n[0:13], bad[0:13], dc[0:3];

sp_pair #(.AW(7),  .DW(32), .SEED(11)) cue32(clk, run, n[0], bad[0]);
sp_pair #(.AW(7),  .DW(24), .SEED(12)) cue24(clk, run, n[1], bad[1]);
rom_pair #(.AW(12), .DW(8),  .MIF("rtl/gdbios/gdbios.mif"), .HEX("rtl/gdbios/gdbios.hex")) blob(clk, run, n[2], bad[2]);
rom_pair #(.AW(9),  .DW(16), .MIF("rtl/gdbios/gdext.mif"),  .HEX("rtl/gdbios/gdext.hex"))  ext(clk, run, n[3], bad[3]);
dp_pair #(.AW(11), .DW(16), .SEED(21)) cdring(clk, run, n[4], bad[4], dc[0]);
dp_pair #(.AW(13), .DW(16), .SEED(22)) cart(clk, run, n[5], bad[5], dc[1]);
dp_pair #(.AW(6),  .DW(16), .SEED(23)) eeprom(clk, run, n[6], bad[6], dc[2]);
dp_pair #(.AW(15), .DW(8),  .SEED(24)) memtrack(clk, run, n[7], bad[7], dc[3]);

// the register file: random at any cadence, then as the console drives it (enables one clock in four)
reg  [5:0] aa = 0, ab = 0; reg [31:0] da = 0, db = 0; reg nwa = 1, nwb = 1, ca = 0, cb = 0;
wire [31:0] ra0, ra1, rb0, rb1; reg [31:0] rn = 0, rbad = 0, rsame = 0, rmix = 0; integer s = 5;
ref_rd64x32 rr(.qa(ra0), .qb(rb0), .nwea(nwa), .clka(ca), .aa(aa), .da(da), .nweb(nwb), .clkb(cb), .ab(ab), .db(db), .sys_clk(clk));
_rd64x32    rt(.qa(ra1), .qb(rb1), .nwea(nwa), .clka(ca), .aa(aa), .da(da), .nweb(nwb), .clkb(cb), .ab(ab), .db(db), .sys_clk(clk));
assign n[8] = rn; assign bad[8] = rbad;
always @(negedge clk) if (run) begin
	if (rn > 3) if (ra0 !== ra1 || rb0 !== rb1) begin rbad = rbad + 1; if (rbad < 4) $display("FAIL rd64x32 %0t: %h %h, DE10 %h %h", $time, ra1, rb1, ra0, rb0); end
	if (aa == ab && ~nwa & ca & ~nwb & cb) rsame = rsame + 1;
	if (aa == ab && (~nwa & ca) != (~nwb & cb)) rmix = rmix + 1;
	rn = rn + 1;
	if (rn < N/2 || rn[1:0] == 0) begin
		aa = ($random(s) & 1) ? $random(s) & 3 : $random(s); ab = ($random(s) & 1) ? $random(s) & 3 : $random(s);
		da = $random(s); db = $random(s); nwa = $random(s); nwb = $random(s);
	end
	if (rn < N/2) begin ca = $random(s); cb = $random(s); end else begin ca = rn[1:0] == 1; cb = rn[1:0] == 1; end
end

reg [9:0] ga = 0; reg [31:0] gd = 0; reg gc = 1, gw = 1; integer g = 7;
wire [31:0] g0, g1; wire goe0, goe1; reg [31:0] gn = 0, gbad = 0;
ref_aba032a gr(.z_out(g0), .z_oe(goe0), .z_in(gd), .cs(gc), .we(gw), .a(ga), .sys_clk(clk));
_aba032a    gt(.z_out(g1), .z_oe(goe1), .z_in(gd), .cs(gc), .we(gw), .a(ga), .sys_clk(clk));
wire [15:0] p0, p1, l0, l1; wire po0, po1, lo0, lo1; reg [31:0] pbad = 0, lbad = 0;
ref_ab8016a pr(.z_out(p0), .z_oe(po0), .z_in(gd[15:0]), .cen(gc), .rw(gw), .a(ga[7:0]), .sys_clk(clk));
_ab8016a    pt(.z_out(p1), .z_oe(po1), .z_in(gd[15:0]), .cen(gc), .rw(gw), .a(ga[7:0]), .sys_clk(clk));
ref_ab8616a lr(.z_out(l0), .z_oe(lo0), .z_in(gd[15:0]), .cen(gc), .rw(gw), .a(ga[8:0]), .sys_clk(clk));
_ab8616a    lt(.z_out(l1), .z_oe(lo1), .z_in(gd[15:0]), .cen(gc), .rw(gw), .a(ga[8:0]), .sys_clk(clk));
assign n[9] = gn; assign bad[9] = gbad; assign n[10] = gn; assign bad[10] = pbad; assign n[11] = gn; assign bad[11] = lbad;
always @(negedge clk) if (run) begin
	if (gn > 3) begin
		if (g0 !== g1 || goe0 !== goe1) begin gbad = gbad + 1; if (gbad < 4) $display("FAIL aba032a %0t: %h %b, DE10 %h %b", $time, g1, goe1, g0, goe0); end
		if (p0 !== p1 || po0 !== po1) begin pbad = pbad + 1; if (pbad < 4) $display("FAIL ab8016a %0t: %h, DE10 %h", $time, p1, p0); end
		if (l0 !== l1 || lo0 !== lo1) begin lbad = lbad + 1; if (lbad < 4) $display("FAIL ab8616a %0t: %h, DE10 %h", $time, l1, l0); end
	end
	gn = gn + 1; ga = ($random(g) & 1) ? $random(g) & 3 : $random(g); gd = $random(g); gc = $random(g); gw = $random(g);
end

// the ROMs of de25/rtl/jag_roms_a5.sv, every address
reg [9:0] ra = 0; reg rc = 0; reg [31:0] mn = 0, mbad = 0, sbad = 0;
wire [7:0] r0, r1, e0, e1, b0, b1; wire [26:0] mg0, mg1, mj0, mj1; wire [15:0] s0, s1; wire so0, so1;
ref_ra8008a c0(.z(r0), .clk(1'b0), .a(ra[7:0]), .sys_clk(clk)); _ra8008a c1(.z(r1), .clk(1'b0), .a(ra[7:0]), .sys_clk(clk));
ref_ra8008b c2(.z(e0), .clk(1'b0), .a(ra[7:0]), .sys_clk(clk)); _ra8008b c3(.z(e1), .clk(1'b0), .a(ra[7:0]), .sys_clk(clk));
ref_ra8008c c4(.z(b0), .clk(1'b0), .a(ra[7:0]), .sys_clk(clk)); _ra8008c c5(.z(b1), .clk(1'b0), .a(ra[7:0]), .sys_clk(clk));
ref_ra6032a #(.JERRY(0)) m0(.z(mg0), .clk(1'b0), .a(ra[5:0]), .sys_clk(clk)); _ra6032a #(.JERRY(0)) m1(.z(mg1), .clk(1'b0), .a(ra[5:0]), .sys_clk(clk));
ref_ra6032a #(.JERRY(1)) m2(.z(mj0), .clk(1'b0), .a(ra[5:0]), .sys_clk(clk)); _ra6032a #(.JERRY(1)) m3(.z(mj1), .clk(1'b0), .a(ra[5:0]), .sys_clk(clk));
ref_raa016a si0(.z_out(s0), .z_oe(so0), .cs(rc), .a(ra), .sys_clk(clk)); _raa016a si1(.z_out(s1), .z_oe(so1), .cs(rc), .a(ra), .sys_clk(clk));
assign n[12] = mn; assign bad[12] = mbad; assign n[13] = mn; assign bad[13] = sbad;
always @(negedge clk) if (run) begin
	if (mn > 2 && {r0, e0, b0, mg0, mj0} !== {r1, e1, b1, mg1, mj1}) mbad = mbad + 1;
	if (mn > 2 && {s0, so0} !== {s1, so1}) sbad = sbad + 1;
	mn = mn + 1; ra = ra + 1'b1; rc = $random(g);
end

reg [8*8-1:0] name[0:13];
integer i, f;
initial begin
	name[0] = "cue32"; name[1] = "cue24"; name[2] = "gdbios"; name[3] = "gdext"; name[4] = "cdring"; name[5] = "cart";
	name[6] = "eeprom"; name[7] = "memtrack"; name[8] = "rd64x32"; name[9] = "aba032a"; name[10] = "ab8016a"; name[11] = "ab8616a";
	name[12] = "roms"; name[13] = "sinerom";
	if ($value$plusargs("N=%d", N)) ;
	#20 run = 1; repeat (N) @(posedge clk); run = 0; f = 0;
	for (i = 0; i < 14; i = i + 1) begin
		$display("%0s: %0d clocks, %0d differences", name[i], n[i], bad[i]);
		if (bad[i] != 0 || n[i] < N - 2) f = f + 1;
	end
	$display("rd64x32: %0d double writes of one word, %0d reads of the word the other port writes", rsame, rmix);
	if (rsame < 100 || rmix < 100) f = f + 1;
	if (f != 0) $display("jag_ram: FAIL"); else $display("jag_ram: PASS");
	$finish;
end
endmodule
