// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/dpram_a5.sv against rtl/mem/dpram.v, the DE10's file, on a model of the altsyncram modes it asks for:
// same outputs on every clock, but where the DE10 form promises nothing (one port reads the word the other writes).
`timescale 1ns/1ns
module altsyncram #(parameter wrcontrol_wraddress_reg_b = "", address_reg_b = "", indata_reg_b = "", numwords_a = 1, numwords_b = 1,
	widthad_a = 1, widthad_b = 1, width_a = 1, width_b = 1, width_byteena_a = 1, width_byteena_b = 1, init_file = "",
	clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	intended_device_family = "", lpm_type = "", operation_mode = "", outdata_aclr_a = "", outdata_aclr_b = "", address_aclr_b = "",
	outdata_reg_a = "", outdata_reg_b = "", power_up_uninitialized = "", read_during_write_mode_mixed_ports = "",
	read_during_write_mode_port_a = "", read_during_write_mode_port_b = "")
(
	input [widthad_a-1:0] address_a, input [widthad_b-1:0] address_b, input clock0, clock1, input [width_a-1:0] data_a,
	input [width_b-1:0] data_b, input wren_a, wren_b, output reg [width_a-1:0] q_a, output reg [width_b-1:0] q_b,
	input aclr0, aclr1, addressstall_a, addressstall_b, byteena_a, byteena_b, clocken0, clocken1, clocken2, clocken3,
	output eccstatus, input rden_a, rden_b
);
localparam R = width_a / width_b;                     // DUAL_PORT here: a wide write port, the low word first
reg [width_b-1:0] m [0:numwords_b-1];
integer i;
initial begin
	for (i = 0; i < numwords_b; i = i + 1) m[i] = 0;
	if (outdata_reg_b != "UNREGISTERED" || power_up_uninitialized != "FALSE" || init_file != "") $display("FAIL model: a mode it does not have");
end
wire two = (operation_mode == "BIDIR_DUAL_PORT");
always @(posedge clock0) begin                        // the bench drives both clocks as one, as the core does
	if (wren_a) for (i = 0; i < R; i = i + 1) m[address_a * R + i] <= data_a[i * width_b +: width_b];
	if (two & wren_b) m[address_b] <= data_b;
	if (two) q_a <= wren_a ? data_a : (wren_b && address_a == address_b) ? {width_a{1'bx}} : m[address_a];
	q_b <= (two & wren_b) ? data_b : (wren_a && address_b / R == address_a) ? {width_b{1'bx}} : m[address_b];
	if (two & wren_a & wren_b & (address_a == address_b)) m[address_a] <= {width_b{1'bx}};
end
endmodule

module tb;
reg clk = 0;
always #5 clk = ~clk;
integer errors = 0, n = 0, dc = 0;
reg [11:0] aa, ab; reg [7:0] da, db; reg wa = 0, wb = 0;
wire [7:0] qa0, qa1, qb0, qb1, qs0, qs1;
dpram_de10 #(12, 8) D0(.clock_a(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(qa0), .clock_b(clk), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(qb0));
dpram      #(12, 8) D1(.clock_a(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(qa1), .clock_b(clk), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(qb1));
spram_de10 #(11, 8) S0(.clock(clk), .address(aa[10:0]), .data(da), .wren(wa), .q(qs0));
spram      #(11, 8) S1(.clock(clk), .address(aa[10:0]), .data(da), .wren(wa), .q(qs1));
reg rst = 1, cw = 0, cr = 0; reg [63:0] cd; wire [15:0] c0, c1;
cpram_de10 C0(.clock(clk), .reset(rst), .wr(cw), .data(cd), .rd(cr), .q(c0));
cpram      C1(.clock(clk), .reset(rst), .wr(cw), .data(cd), .rd(cr), .q(c1));

task cmp(input [15:0] x, y, input integer k);
	if (^x === 1'bx) dc = dc + 1;
	else begin n = n + 1; if (x !== y) begin errors = errors + 1; if (errors < 9) $display("FAIL %0d: DE10 %h DE25 %h at %0t", k, x, y, $time); end end
endtask
integer t;
initial begin
	for (t = 0; t < 400000; t = t + 1) begin
		aa = $random; ab = ($random & 3) ? $random : aa; if ($random & 1) begin aa[11:5] = 0; ab[11:5] = 0; end
		da = $random; db = $random; wa = ($random & 7) == 0; wb = ($random & 7) == 0; if (wa & wb & (aa == ab)) wb = 0;
		cd = {$random, $random}; rst = ($random & 1023) == 0; cw = (t % 700) < 128 + ($random & 3); cr = (t % 700) >= 140 && ($random & 7);
		@(posedge clk); #1;
		if (t > 2) begin cmp(qa0, qa1, 1); cmp(qb0, qb1, 2); cmp(qs0, qs1, 3); cmp(c0, c1, 4); end
	end
	$display("%s neogeo_ram: %0d outputs compared, %0d where the DE10 form promises nothing, %0d errors", (errors || n < 1000000) ? "FAIL" : "PASS", n, dc, errors);
	$finish;
end
endmodule
