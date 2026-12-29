// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/lynx_ram.sh: lynx_a5_tdp beside altsyncram with rtl/dpram.vhd's parameters, for the core's two instances.
// Port A's enable is `ce`: off three clocks in four, on in every clock, or random. Port B is always enabled.
`timescale 1ns/1ps
module ram_pair #(parameter AW = 8, DW = 8, ENMODE = 0, SEED = 1) (input clk, input run, output integer bad, output integer n);
reg           en = 0, wa = 0, wb = 0;
reg  [AW-1:0] aa = 0, ab = 0;
reg  [DW-1:0] da = 0, db = 0;
wire [DW-1:0] qa, qb, ra, rb;
integer s = SEED, c = 0;
reg clash = 0, clash_a = 0, clash_b = 0;
initial begin bad = 0; n = 0; end

lynx_a5_tdp #(.AW(AW), .DW(DW)) dut(.clk(clk), .en_a(en), .addr_a(aa), .d_a(da), .we_a(wa), .q_a(qa),
	.en_b(1'b1), .addr_b(ab), .d_b(db), .we_b(wb), .q_b(qb));
altsyncram #(.address_reg_b("CLOCK1"), .clock_enable_input_a("NORMAL"), .clock_enable_input_b("NORMAL"),
	.clock_enable_output_a("BYPASS"), .clock_enable_output_b("BYPASS"), .indata_reg_b("CLOCK1"), .intended_device_family("Cyclone V"),
	.lpm_type("altsyncram"), .numwords_a(1<<AW), .numwords_b(1<<AW), .operation_mode("BIDIR_DUAL_PORT"), .outdata_aclr_a("NONE"),
	.outdata_aclr_b("NONE"), .outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"), .power_up_uninitialized("FALSE"),
	.read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"), .read_during_write_mode_port_b("NEW_DATA_NO_NBE_READ"), .widthad_a(AW),
	.widthad_b(AW), .width_a(DW), .width_b(DW), .width_byteena_a(1), .width_byteena_b(1), .wrcontrol_wraddress_reg_b("CLOCK1"))
	ref_ram(.clock0(clk), .clock1(clk), .clocken0(en), .clocken1(1'b1), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(ra),
	.address_b(ab), .data_b(db), .wren_b(wb), .q_b(rb));

// inputs change after the falling edge; a word that one port writes while the other reads it is don't care, so skipped
always @(negedge clk) begin
	if (n > 0 && !clash_a && qa !== ra) begin bad = bad + 1; if (bad < 4) $display("%m %0t: q_a %h, altsyncram %h", $time, qa, ra); end
	if (n > 0 && !clash_b && qb !== rb) begin bad = bad + 1; if (bad < 4) $display("%m %0t: q_b %h, altsyncram %h", $time, qb, rb); end
	if (run) begin
		n = n + 1; c = (c + 1) % 4;
		en = (ENMODE == 0) ? (c == 0) : (ENMODE == 1) ? 1'b1 : $random(s);
		aa = $random(s) & ((n & 1024) ? {AW{1'b1}} : 15); ab = $random(s) & ((n & 1024) ? {AW{1'b1}} : 15);
		da = $random(s); db = $random(s); wa = $random(s); wb = ($random(s) & 3) == 0;
		if (en && wa && wb && aa == ab) wb = 0;   // both ports writing one word is undefined in both
		if (en) clash_a = wb && aa == ab;         // held with the answer until the next enabled clock
		clash_b = en && wa && aa == ab;
	end
end
endmodule

module lynx_ram_tb;
parameter N = 200000;
reg clk = 0, run = 0;
always #5 clk = ~clk;
wire integer b0, b1, b2, b3, n0, n1, n2, n3;
ram_pair #(.AW(16), .ENMODE(0), .SEED(1)) iram_ce4(clk, run, b0, n0);
ram_pair #(.AW(16), .ENMODE(1), .SEED(2)) iram_ce1(clk, run, b1, n1);
ram_pair #(.AW(16), .ENMODE(2), .SEED(3)) iram_rnd(clk, run, b2, n2);
ram_pair #(.AW(9),  .ENMODE(1), .SEED(4)) shadow(clk, run, b3, n3);
initial begin
	#22 run = 1;
	repeat (N) @(posedge clk);
	$display("clocks %0d %0d %0d %0d, differences %0d %0d %0d %0d", n0, n1, n2, n3, b0, b1, b2, b3);
	if (b0 + b1 + b2 + b3 == 0 && n0 > N - 10) $display("PASS lynx_ram"); else $display("FAIL lynx_ram");
	$finish;
end
endmodule
