// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/mcd_ram_a5.vhd's entities (GHDL's netlist of each shape the core uses) against Intel's altsyncram with
// rtl/bram.vhd's parameters: random traffic, colliding addresses often (tb/de25/megacd_ram.sh).
`timescale 1ns/1ps
`define PORTS(m) m u(.clock(clk), .address_a(aa), .data_a(da), .enable_a(1'b1), .wren_a(wa), .q_a(qa), .cs_a(ca), \
	.address_b(ab), .data_b(db), .enable_b(1'b1), .wren_b(wb), .q_b(qb), .cs_b(cb));

module dif #(parameter integer ID = 0, AWA = 8, DWA = 8, AWB = 8, DWB = 8, N = 20000, WA = 1, WB = 1)
	(input clk, output reg done = 0, output integer err, cmp, old);
reg [AWA-1:0] aa = 0; reg [AWB-1:0] ab = 0; reg [DWA-1:0] da = 0; reg [DWB-1:0] db = 0;
reg wa = 0, wb = 0, ca = 1, cb = 1;
wire [DWA-1:0] qa, ra, rac; wire [DWB-1:0] qb, rb, rbc;
generate case (ID)
	0: begin : g `PORTS(d_9_8_9_8) end      // DualPortRAM: background line buffers
	1: begin : g `PORTS(d_9_7_9_7) end      // sprite line buffers
	2: begin : g `PORTS(d_6_7_6_7) end
	3: begin : g `PORTS(d_6_35_6_35) end
	4: begin : g `PORTS(d_6_9_6_9) end      // CRAM
	5: begin : g `PORTS(d_5_11_5_11) end    // VSRAM
	6: begin : g `PORTS(d_7_8_7_8) end      // obj_cache's bytes
	7: begin : g `PORTS(d_14_8_14_8) end    // VRAM
	8: begin : g `PORTS(d_13_8_13_8) end    // Z80 RAM
	9: begin : g `PORTS(d_16_8_16_8) end    // PCM RAM
	10: begin : g `PORTS(d_14_8_13_16) end  // CDC RAM
	11: begin : g `PORTS(d_13_8_12_16) end  // backup RAM
	12: begin : g `PORTS(d_9_8_8_16) end    // the cartridge save buffer
endcase endgenerate
altsyncram #(.address_reg_b("CLOCK1"), .clock_enable_input_a("NORMAL"), .clock_enable_input_b("NORMAL"),
	.clock_enable_output_a("BYPASS"), .clock_enable_output_b("BYPASS"), .indata_reg_b("CLOCK1"),
	.intended_device_family("Cyclone V"), .lpm_type("altsyncram"), .numwords_a(1<<AWA), .numwords_b(1<<AWB),
	.operation_mode("BIDIR_DUAL_PORT"), .outdata_aclr_a("NONE"), .outdata_aclr_b("NONE"),
	.outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"), .power_up_uninitialized("FALSE"),
	.read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"), .read_during_write_mode_port_b("NEW_DATA_NO_NBE_READ"),
	.widthad_a(AWA), .widthad_b(AWB), .width_a(DWA), .width_b(DWB), .width_byteena_a(1), .width_byteena_b(1),
	.wrcontrol_wraddress_reg_b("CLOCK1"))
r(.address_a(aa), .address_b(ab), .clock0(clk), .clock1(clk), .clocken0(1'b1), .clocken1(1'b1),
	.data_a(da), .data_b(db), .wren_a(wa & ca), .wren_b(wb & cb), .q_a(ra), .q_b(rb));
assign rac = ca ? ra : '1;
assign rbc = cb ? rb : '1;

// the bench's own copy, in A's words: what a read met by the other port's write of that clock must give (old data)
localparam R = DWB / DWA;
reg [DWA-1:0] m [0:(1<<AWA)-1];
reg [DWA-1:0] oa; reg [DWB-1:0] ob; reg xa = 0, xb = 0, live = 0;
integer i, k, seed;
reg [31:0] x;
initial begin err = 0; cmp = 0; old = 0; seed = ID * 7 + 1; for (i = 0; i < (1<<AWA); i = i + 1) m[i] = 0; end
always @(posedge clk) begin : model
	reg wwa, wwb, hit;
	wwa = wa & ca; wwb = wb & cb; hit = (aa / R) == ab;
	xa <= wwb & ~wwa & hit; xb <= wwa & ~wwb & hit;
	oa <= m[aa]; for (k = 0; k < R; k = k + 1) ob[k*DWA +: DWA] <= m[ab * R + k];
	if (wwa) m[aa] = da;
	if (wwb) for (k = 0; k < R; k = k + 1) m[ab * R + k] = db[k*DWA +: DWA];
end
integer n = 0;
always @(negedge clk) if (!done) begin
	if (live) begin
		if (xa) begin old = old + 1; if (ca && qa !== oa) begin err = err + 1; if (err < 5) $display("FAIL %0d q_a %h, old word %h", ID, qa, oa); end end
		else if (^rac !== 1'bx) begin cmp = cmp + 1; if (qa !== rac) begin err = err + 1; if (err < 5) $display("FAIL %0d q_a %h ref %h", ID, qa, rac); end end
		if (xb) begin old = old + 1; if (cb && qb !== ob) begin err = err + 1; if (err < 5) $display("FAIL %0d q_b %h, old word %h", ID, qb, ob); end end
		else if (^rbc !== 1'bx) begin cmp = cmp + 1; if (qb !== rbc) begin err = err + 1; if (err < 5) $display("FAIL %0d q_b %h ref %h", ID, qb, rbc); end end
	end
	live <= 1; n = n + 1; if (n >= N) done <= 1;
end
// inputs change just after the clock, so a check sees outputs beside the next access's inputs
always @(posedge clk) if (!done) begin
	#1 x = $random(seed);
	aa <= x[8] ? x[31:16] : {x[20:17]}; ab <= x[9] ? $random(seed) : ({x[20:17]} / R) ^ x[10];
	da <= {$random(seed), $random(seed)}; db <= {$random(seed), $random(seed)};
	wa <= WA & (x[3:0] < 6);
	wb <= WB & (x[7:4] < 6);
	ca <= x[14:11] != 0; cb <= x[27:24] != 0;
end
// two writes to one word in one clock are undefined on the DE10: never made
always @(aa, ab, wa, wb) if (wa & wb & ((aa / R) == ab)) wb = 0;
endmodule

module megacd_ram_tb;
parameter integer N = 20000;
reg clk = 0;
always #5 clk = ~clk;
wire [12:0] done;
integer e [0:12], c [0:12], o [0:12];
`define D(i, awa, dwa, awb, dwb) dif #(i, awa, dwa, awb, dwb, N) d``i(.clk(clk), .done(done[i]), .err(), .cmp(), .old());
`D(0, 9, 8, 9, 8) `D(1, 9, 7, 9, 7) `D(2, 6, 7, 6, 7) `D(3, 6, 35, 6, 35) `D(4, 6, 9, 6, 9) `D(5, 5, 11, 5, 11)
`D(6, 7, 8, 7, 8) `D(7, 14, 8, 14, 8) `D(8, 13, 8, 13, 8) `D(9, 16, 8, 16, 8) `D(10, 14, 8, 13, 16)
`D(11, 13, 8, 12, 16) `D(12, 9, 8, 8, 16)

// spram, the word RAM's 65536 x 16
reg [15:0] sa = 0, sd = 0; reg sw = 0, sc = 1, slive = 0; wire [15:0] sq, sr;
spram_16_16 s(.clock(clk), .address(sa), .data(sd), .enable(1'b1), .wren(sw), .q(sq), .cs(sc));
altsyncram #(.clock_enable_input_a("BYPASS"), .clock_enable_output_a("BYPASS"), .intended_device_family("Cyclone V"),
	.lpm_type("altsyncram"), .numwords_a(65536), .operation_mode("SINGLE_PORT"), .outdata_aclr_a("NONE"),
	.outdata_reg_a("UNREGISTERED"), .power_up_uninitialized("FALSE"),
	.read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"), .widthad_a(16), .width_a(16), .width_byteena_a(1))
srf(.address_a(sa), .clock0(clk), .data_a(sd), .wren_a(sw & sc), .q_a(sr));
integer serr = 0, scmp = 0, seed = 5;
always @(negedge clk) begin
	if (slive && ^sr !== 1'bx) begin scmp = scmp + 1; if (sq !== (sc ? sr : 16'hFFFF)) serr = serr + 1; end
	slive <= 1; sa <= ($random(seed) & 1) ? $random(seed) : ($random(seed) & 15); sd <= $random(seed);
	sw <= ($random(seed) & 3) == 0; sc <= ($random(seed) & 15) != 0;
end

// obj_cache: byte enables land on their bytes
reg [3:0] be = 0; reg [31:0] od = 0; reg [6:0] ora = 0, owa = 0; reg ow = 0; wire [31:0] oq;
obj_cache oc(.byteena_a(be), .clock(clk), .data(od), .rdaddress(ora), .wraddress(owa), .wren(ow), .q(oq));
reg [31:0] om [0:127]; reg [31:0] oe; reg olive = 0; integer oerr = 0, ocmp = 0, j;
initial for (j = 0; j < 128; j = j + 1) om[j] = 0;
always @(posedge clk) begin oe <= om[ora]; if (ow) for (j = 0; j < 4; j = j + 1) if (be[j]) om[owa][8*j +: 8] = od[8*j +: 8]; end
always @(negedge clk) begin
	if (olive) begin ocmp = ocmp + 1; if (oq !== oe) oerr = oerr + 1; end
	olive <= 1; be <= $random(seed); od <= $random(seed); ora <= $random(seed); owa <= $random(seed); ow <= $random(seed);
end

integer err, cmp, old;
initial begin
	wait (&done); repeat (4) @(posedge clk);
	err = serr + oerr; cmp = scmp + ocmp; old = 0;
`define S(i) err = err + d``i.err; cmp = cmp + d``i.cmp; old = old + d``i.old; if (d``i.old == 0 || d``i.cmp < N) begin err = err + 1; $display("FAIL shape %0d barely tested", i); end
	`S(0) `S(1) `S(2) `S(3) `S(4) `S(5) `S(6) `S(7) `S(8) `S(9) `S(10) `S(11) `S(12)
	if (err != 0 || scmp < N/2) $display("FAILED megacd_ram: %0d errors (spram %0d, obj_cache %0d)", err, serr, oerr);
	else $display("PASS megacd_ram: %0d reads equal to altsyncram's, %0d cross-port reads give the old word", cmp, old);
	$finish(0);
end
endmodule
