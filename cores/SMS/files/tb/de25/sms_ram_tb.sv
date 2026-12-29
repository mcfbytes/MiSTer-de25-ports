// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sms_ram_a5.sv against a reference written from the DE10's altsyncram settings (rtl/spram.vhd, dpram.vhd): a port
// reads its own new data, mixed ports OLD_DATA or don't-care.
`timescale 1ns/1ps
module sms_ram_tb;
parameter AW = 6;
reg clk = 0; always #5 clk = ~clk;
reg [AW-1:0] aa = 0, ab = 0; reg [7:0] da = 0, db = 0; reg wa = 0, wb = 0;
wire [7:0] qs, qa0, qb0, qa1, qb1, qr;
sms_a5_sp    #(.AW(AW)) sp(.clk(clk), .addr(aa), .d(da), .we(wa), .q(qs));
sms_a5_spram #(.AW(AW)) sw(.clock(clk), .address(aa), .data(da), .wren(wa), .q(qr));
sms_a5_nvram #(.AW(AW)) dc(.clock_a(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(qa0),
	.clock_b(clk), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(qb0));
sms_a5_tdp #(.AW(AW), .OLD(1)) od(.clk(clk), .addr_a(aa), .d_a(da), .we_a(wa), .q_a(qa1), .addr_b(ab), .d_b(8'h00), .we_b(1'b0), .q_b(qb1));
// two writing ports in OLD mode: not a use in this core, held to the same rule but for two writes to one word
wire [7:0] qa2, qb2;
sms_a5_tdp #(.AW(AW), .OLD(1)) o2(.clk(clk), .addr_a(aa), .d_a(da), .we_a(wa), .q_a(qa2), .addr_b(ab), .d_b(db), .we_b(wb), .q_b(qb2));

reg [7:0] ms [0:2**AW-1], m0 [0:2**AW-1], m2 [0:2**AW-1];
reg [7:0] rs, ra0, rb0, rb1, ra2, rb2; reg ka0, kb0, go = 0;
integer i, n = 0, bad = 0, hits = 0;
initial for (i = 0; i < 2**AW; i = i + 1) begin ms[i] = 0; m0[i] = 8'hFF; m2[i] = 0; end
always @(posedge clk) begin : model
	rs = wa ? da : ms[aa]; rb1 = ms[ab];
	ra0 = wa ? da : m0[aa]; rb0 = wb ? db : m0[ab];
	ka0 = wa || !(wb && ab == aa); kb0 = wb || !(wa && ab == aa);
	ra2 = wa ? da : m2[aa]; rb2 = wb ? db : m2[ab];
	if ((wa || wb) && aa == ab) hits = hits + 1;
	if (wa) begin ms[aa] = da; m0[aa] = da; m2[aa] = da; end
	if (wb) begin m0[ab] = db; m2[ab] = db; end
	go = 1;
end
task automatic chk(input string s, input [7:0] got, want); begin
	n = n + 1; if (got !== want) begin bad = bad + 1; if (bad < 6) $display("%s: %h, wanted %h at %0t", s, got, want, $time); end
end endtask
always @(negedge clk) if (go) begin
	chk("sp", qs, rs); chk("spram", qr, rs); chk("old a", qa1, rs); chk("old b", qb1, rb1);
	if (ka0) chk("dc a", qa0, ra0); if (kb0) chk("dc b", qb0, rb0);
	chk("old2 a", qa2, ra2); chk("old2 b", qb2, rb2);
	aa = ($urandom % 3) ? $urandom : aa; ab = ($urandom % 3) ? aa ^ ($urandom % 2) : $urandom;
	da = $urandom; db = $urandom; wa = $urandom; wb = $urandom;
	if (wa && wb && aa == ab) wb = 0;      // undefined on the DE10 too
end
initial begin #2000000; if (bad == 0 && hits > 5000) $display("PASS %0d compares, %0d collisions", n, hits); else $display("FAIL %0d wrong of %0d, %0d collisions", bad, n, hits); $finish; end
endmodule
