// SPDX-License-Identifier: GPL-3.0-or-later
// The requesters of one side of taito_sdram_tb.sv. Each channel has its own bank and its own rows, so a word's value
// is known from the requester that wrote it. ch3 writes (the ROM load's channel) and reads.
integer wrong = 0, checked = 0, wrote = 0, s1 = SEED + 1, s2 = SEED + 2, s3 = SEED + 3, s4 = SEED + 4, i, lat[0:3];
reg [3:0] fin = 0;
reg [15:0] ref0 [0:(1<<18)-1];
reg [15:0] ref1 [0:(1<<18)-1];
initial begin
	done = 0;
	for (i = 0; i < 4; i = i + 1) lat[i] = 0;
	#1;
	for (i = 0; i < (1<<18); i = i + 1) begin
		ref0[i] = (i * 40503) ^ (i >> 5) ^ 16'h5a3c; ref1[i] = (i * 25173) ^ (i >> 3) ^ 16'ha5c3;
		c0.mem[i] = ref0[i]; c1.mem[i] = ref1[i];
	end
end
// an address: chip, bank = the channel, row below 64, column anywhere
function [26:0] pick(input integer r, input [1:0] bank);
	reg chip; reg [12:0] row; reg [9:0] col;
	begin
		chip = r[30]; row = {7'd0, r[15:10]}; col = r[9:0];
		pick = {chip, col[9], bank, row, col[8:0], 1'b0};
	end
endfunction
// the word k of the burst that starts at address x (sequential, wraps within 4)
function [15:0] word(input [26:0] x, input integer k);
	reg [9:0] col; reg [1:0] low; reg [17:0] at;
	begin
		col = {x[25], x[9:1]}; low = col[1:0] + k[1:0];
		at = {x[24:23], x[15:10], col[9:2], low};
		word = x[26] ? ref1[at] : ref0[at];
	end
endfunction

`define WAITACK(ak, rq) k = 0; while (ak !== rq && k < 4000) begin @(negedge clk); k = k + 1; end if (k >= 4000) begin wrong = wrong + 1; $display("FAIL %m no answer"); end

initial begin : r1
	integer k, j, m;
	wait (!init); repeat (25000) @(negedge clk);
	for (m = 0; m < N; m = m + 1) begin
		if (($random(s1) & 1) == 0) repeat ($random(s1) & 63) @(negedge clk);
		ad1 = pick($random(s1), 2'd0); ad1[2:0] = 0; rq1 = ~rq1; `WAITACK(ak1, rq1)
		for (j = 0; j < `CH1W/16; j = j + 1) begin checked = checked + 1; if (q1[16*j +: 16] !== word(ad1, j)) begin wrong = wrong + 1; if (wrong < 6) $display("FAIL %m ch1 word %0d %h %h at %0t", j, q1[16*j +: 16], word(ad1, j), $time); end end
		@(negedge clk);
	end
	fin[0] = 1;
end
initial begin : r2
	integer k, m;
	wait (!init); repeat (25000) @(negedge clk);
	for (m = 0; m < N; m = m + 1) begin
		if (($random(s2) & 1) == 0) repeat ($random(s2) & 63) @(negedge clk);
		ad2 = pick($random(s2), 2'd1); rq2 = ~rq2; `WAITACK(ak2, rq2)
		checked = checked + 1; if (q2 !== word(ad2, 0)) begin wrong = wrong + 1; if (wrong < 6) $display("FAIL %m ch2 %h %h at %0t", q2, word(ad2, 0), $time); end
		@(negedge clk);
	end
	fin[1] = 1;
end
initial begin : r3
	integer k, j, m; reg [17:0] at;
	wait (!init); repeat (25000) @(negedge clk);
	for (m = 0; m < N; m = m + 1) begin
		if (($random(s3) & 3) == 0) repeat ($random(s3) & 31) @(negedge clk);
		ad3 = pick($random(s3), 2'd2); rnw = ($random(s3) & 1) != 0;
		if (rnw) begin
			ad3[2:0] = 0; rq3 = ~rq3; `WAITACK(ak3, rq3)
			for (j = 0; j < 4; j = j + 1) begin checked = checked + 1; if (q3[16*j +: 16] !== word(ad3, j)) begin wrong = wrong + 1; if (wrong < 6) $display("FAIL %m ch3 word %0d at %0t", j, $time); end end
		end else begin
			din = $random(s3); be = 1 + ($random(s3) & 32'h7fffffff) % 3; rq3 = ~rq3; `WAITACK(ak3, rq3)
			at = {ad3[24:23], ad3[15:10], ad3[25], ad3[9:1]};
			if (ad3[26]) begin if (be[0]) ref1[at][7:0] = din[7:0]; if (be[1]) ref1[at][15:8] = din[15:8]; end
			else         begin if (be[0]) ref0[at][7:0] = din[7:0]; if (be[1]) ref0[at][15:8] = din[15:8]; end
			wrote = wrote + 1;
		end
		@(negedge clk);
	end
	fin[2] = 1;
end
initial begin : r4
	integer k, j, m;
	wait (!init); repeat (25000) @(negedge clk);
	for (m = 0; m < N; m = m + 1) begin
		if (($random(s4) & 1) == 0) repeat ($random(s4) & 63) @(negedge clk);
		ad4 = pick($random(s4), 2'd3); ad4[2:0] = 0; rq4 = ~rq4; `WAITACK(ak4, rq4)
		for (j = 0; j < 4; j = j + 1) begin checked = checked + 1; if (q4[16*j +: 16] !== word(ad4, j)) begin wrong = wrong + 1; if (wrong < 6) $display("FAIL %m ch4 word %0d at %0t", j, $time); end end
		@(negedge clk);
	end
	fin[3] = 1;
end
// blanking, as the core's doRefresh
initial forever begin repeat (5000) @(negedge clk); doRefresh = 1; repeat (900) @(negedge clk); doRefresh = 0; end
// ACTIVE to the channel's ack, for reads
integer age = -1, who = 0; reg [3:0] ack_q = 0;
always @(negedge clk) begin
	if (age >= 0) age = age + 1;
	if ({ras, cas, we} === 3'b011) begin age = 0; who = ba; end
	if (age > 0 && (rnw || who != 2)) begin
		if (who == 0 && ak1 !== ack_q[0]) begin lat[0] = age; age = -1; end
		if (who == 1 && ak2 !== ack_q[1]) begin lat[1] = age; age = -1; end
		if (who == 2 && ak3 !== ack_q[2]) begin lat[2] = age; age = -1; end
		if (who == 3 && ak4 !== ack_q[3]) begin lat[3] = age; age = -1; end
	end
	ack_q = {ak4, ak3, ak2, ak1};
end
initial begin wait (&fin); repeat (3000) @(negedge clk); done = 1; end
