// SPDX-License-Identifier: GPL-3.0-or-later
// 48 and 32 MHz of one PLL share an edge every 62.5 ns. run48 and run32 are both first seen high at such an edge, after the lock,
// so the core's two dividers stand in the same relation after every start.
module start_a5 (
	input  wire clk48,
	input  wire clk32,
	input  wire locked,
	output reg  run48,
	output reg  run32
);
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] lock_s = 2'b00;
reg       tog = 1'b0;      // turns over every 31.25 ns
reg [2:0] s = 3'b000;      // tog at the last three edges of clk48
reg [1:0] ph = 2'd0;       // the coming edge: 0 the common one, 1 and 2 those after it
reg [3:0] n = 4'd0;
reg       go = 1'b0;
initial begin run48 = 1'b0; run32 = 1'b0; end

always @(posedge clk32) begin
	tog   <= ~tog;
	run32 <= go;
end

// of three edges only the one after the common edge finds tog other than its two neighbours do
wire odd = (s[0] != s[1]) & (s[0] != s[2]);
always @(posedge clk48) begin
	lock_s <= {lock_s[0], locked};
	s      <= {s[1:0], tog};
	ph     <= odd ? 2'd0 : (ph == 2'd2) ? 2'd0 : ph + 2'd1;
	if (!lock_s[1]) begin
		n     <= 4'd0;
		go    <= 1'b0;
		run48 <= 1'b0;
	end else begin
		if (n != 4'd15) n <= n + 4'd1;
		if (n == 4'd15 && ph == 2'd1) go <= 1'b1;   // 10.4 ns before clk32's edge between two common ones
		if (go && ph == 2'd2) run48 <= 1'b1;
	end
end
endmodule
