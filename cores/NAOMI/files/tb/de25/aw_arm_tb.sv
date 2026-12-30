// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/aica_arm.sv's two texts (the DE10's renamed aica_arm_ref) in lockstep on random instructions, data and waits
module aw_arm_tb;
reg clk = 0; always #5 clk = ~clk;
reg rst = 1, fiq = 0, ack = 0; reg [31:0] rd = 0;
wire q0, w0, b0, f0, q1, w1, b1, f1; wire [23:0] a0, a1; wire [31:0] d0, d1;
aica_arm     u0 (.clk(clk), .rst(rst), .ce(1'b1), .fiq(fiq), .mem_req(q0), .mem_we(w0), .mem_byte(b0), .mem_fetch(f0), .mem_addr(a0), .mem_wdata(d0), .mem_ack(ack), .mem_rdata(rd));
aica_arm_ref u1 (.clk(clk), .rst(rst), .ce(1'b1), .fiq(fiq), .mem_req(q1), .mem_we(w1), .mem_byte(b1), .mem_fetch(f1), .mem_addr(a1), .mem_wdata(d1), .mem_ack(ack), .mem_rdata(rd));
integer i, n, seed, bad = 0, fetches = 0, stores = 0; reg [31:0] r;
initial begin
	if (!$value$plusargs("seed=%d", seed)) seed = 1; if (!$value$plusargs("n=%d", n)) n = 2000000;
	repeat (8) @(negedge clk); rst = 0;
	for (i = 0; i < n; i = i + 1) begin
		@(negedge clk);
		if ({q0, w0, b0, f0, a0} !== {q1, w1, b1, f1, a1} || (q0 && w0 && d0 !== d1)) bad = bad + 1;
		ack = 0; r = $random(seed);
		if (q0 && r[1:0] != 0) begin
			ack = 1; if (f0) fetches = fetches + 1; if (w0) stores = stores + 1;
			rd = $random(seed);
			if (f0) begin                       // mostly always, mostly data processing and stores, few branches
				if (r[4:2] != 0) rd[31:28] = 4'he;
				case (r[7:5]) 0, 1, 2: rd[27:26] = 2'b00; 3: begin rd[27:25] = 3'b001; end 4, 5: begin rd[27:25] = 3'b010; rd[20] = r[8]; end 6: begin rd[27:22] = 6'd0; rd[7:4] = 4'b1001; end default: ; endcase
				if (rd[15:12] == 15 && r[9]) rd[15] = 0;
			end else if (r[10]) rd = {{24{r[11]}}, r[19:12]};
		end
		fiq = r[31:24] == 0;
		if (r[23:10] == 0) rst = 1; else rst = 0;
	end
	$display("%s arm: %0d clocks, %0d fetches, %0d stores, %0d differ", bad ? "FAIL" : "PASS", n, fetches, stores, bad); $finish;
end
endmodule
