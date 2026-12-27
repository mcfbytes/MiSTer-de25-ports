// SPDX-License-Identifier: GPL-3.0-or-later
// The cassette averager of Ti994a.sv, a ring in one block RAM, beside upstream's shift register: tb/de25/ti994a_units.sh
// cuts both texts out of the source as modules avg_up and avg_a5. Random samples, every output compared at every clock.
`timescale 1ns/1ps
module ti994a_units_tb;
reg clk = 0; always #10 clk = ~clk;
reg [11:0] d = 0; reg s = 0;
wire ub, ab; wire [11:0] uv, av;
avg_up u(.CLK_50M(clk), .adc_data(d), .adc_sync(s), .bit_o(ub), .avg_o(uv));
avg_a5 a(.CLK_50M(clk), .adc_data(d), .adc_sync(s), .bit_o(ab), .avg_o(av));
integer n, i, bad = 0, edges = 0, seed = 5; reg last = 0;
initial begin
	for (n = 0; n < 6000; n = n + 1) begin
		@(posedge clk); #1 d = (n / 700) % 2 ? $random(seed) : 2048 + ($random(seed) % 100); s = ~s;
		for (i = 0; i < 6 + (n % 5); i = i + 1) begin
			@(posedge clk);
			if (n > 2 && (ub !== ab || uv !== av)) bad = bad + 1;
			if (ab !== last) begin edges = edges + 1; last = ab; end
		end
	end
	if (bad == 0 && edges > 500) $display("PASS ti994a_units averager: %0d samples, %0d edges", n, edges);
	else $display("FAIL ti994a_units averager: %0d differences, %0d edges", bad, edges);
	$finish;
end
endmodule
