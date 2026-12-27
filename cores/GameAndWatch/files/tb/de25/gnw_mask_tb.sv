// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/mask_rom.sv beside the DE10's rtl/ip/mask_rom.v on Intel's altsyncram model. gnw_mask.sh runs it.
`timescale 1ps/1ps
module gnw_mask_tb;
reg clk = 0;
always #5085 clk = ~clk;
reg  [15:0] a = 0;
reg  [39:0] d = 0;
reg         we = 0, we1 = 0, we2 = 0;
wire [39:0] qo, qn;
mask_rom_de10 old(.address(a), .clock(clk), .data(d), .wren(we), .q(qo));
mask_rom      dut(.address(a), .clock(clk), .data(d), .wren(we), .q(qn));
integer i, bad = 0, same = 0, some = 0, seed = 1;
reg [1:0] up = 0;
always @(posedge clk) begin we1 <= we; we2 <= we1; up <= {up[0], 1'b1}; end
// Not compared: the word of a write's own clock, undefined on both boards, and the one clock after the very first edge,
// when the output register has loaded a RAM that has not been clocked yet (mask.sv waits two clocks before it looks)
always @(negedge clk) if (!we2 && up[1]) begin
	same = same + 1; if (qo != 0) some = some + 1;
	if (qn !== qo) begin bad = bad + 1; if (bad < 5) $display("FAIL q at %0t: %h, the DE10's %h", $time, qn, qo); end
end
initial begin
	repeat (4) @(negedge clk);
	for (i = 0; i < 2000; i = i + 1) begin @(negedge clk); a = $unsigned($random(seed)) % 49920; end      // zero at power-up
	for (i = 0; i < 49920; i = i + 1) begin @(negedge clk); a = i; d = {$random(seed), $random(seed)}; we = 1; end
	@(negedge clk); we = 0;
	for (i = 0; i < 49920; i = i + 1) begin @(negedge clk); a = i; end
	for (i = 0; i < 100000; i = i + 1) begin
		@(negedge clk); a = $unsigned($random(seed)) % 49920; d = {$random(seed), $random(seed)}; we = $random(seed) % 4 == 0;
	end
	$display("mask store: %0d clocks compared, %0d of them not zero, %0d differences", same, some, bad);
	if (bad == 0 && same > 120000 && some > 100000) $display("PASS"); else $display("FAIL verdict");
	$finish;
end
endmodule
