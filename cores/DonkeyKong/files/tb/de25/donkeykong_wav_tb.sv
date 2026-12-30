// SPDX-License-Identifier: GPL-3.0-or-later
// dkong_wav_sound as this board has it (MISTER_DE25) beside upstream's text: random request lines, every clock compared.
`timescale 1ns/1ps
module donkeykong_wav_tb;
reg clk = 0; always #20 clk = ~clk;
reg rst_n = 0; reg [2:0] sw = 0;
wire [18:0] a, b;
dkong_wav_sound_ref #(24576000) r(.I_CLK(clk), .I_RSTn(rst_n), .I_SW(sw), .O_ROM_AB(a));
dkong_wav_sound     #(24576000) d(.I_CLK(clk), .I_RSTn(rst_n), .I_SW(sw), .O_ROM_AB(b));
int unsigned n = 0, differ = 0, starts = 0; reg [18:0] last = 0;
always @(negedge clk) if (rst_n) begin
	n++;
	if (a !== b || r.status1 !== d.status1 || r.end_cnt !== d.end_cnt || r.steps_cnt !== d.steps_cnt) differ++;
	if (b != last && b != last + 1'd1) starts++;
	last <= b;
	if ($urandom % 3000 == 0) sw[$urandom % 3] ^= 1'b1;
	if ($urandom % 2000000 == 0) rst_n <= 0;
end else rst_n <= 1;
initial begin
	#1000 rst_n = 1;
	repeat (20000000) @(posedge clk);
	$display("%s donkeykong_wav: %0d clocks, %0d differ, %0d sounds started", differ == 0 && starts > 20 ? "PASS" : "FAIL", n, differ, starts);
	$finish;
end
endmodule
