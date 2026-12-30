// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-6 as this port's bench needs it: CL3, burst 1, the data sheet's limits. A read word is X outside its valid time.
`timescale 1ps/1ps
module raiden_sdram_model #(
	parameter integer STRICT = 1,               // 0: data only, for the DE10 text, whose board has another chip
	parameter integer NREF = 8,
	parameter integer TCK = 6000, TAC = 5500, TOH = 2500, TIS = 1500, TIH = 1000,
	parameter integer TRCD = 18000, TRP = 18000, TRAS = 42000, TRC = 60000, TRFC = 80000, TRRD = 12000, TWR = 15000,
	parameter integer TREFI = 7812500
)
(
	input  wire        clk, cke, cs_n, ras_n, cas_n, we_n,
	input  wire  [1:0] ba,
	input  wire [12:0] a,
	input  wire  [1:0] dqm,
	input  wire [15:0] dq_i,
	output reg  [15:0] dq_o,
	output reg         dq_o_oe
);
integer errors = 0, reads = 0, writes = 0, refreshes = 0, init_ref = 0, i;
reg [15:0] mem [0:(1<<19)-1];                   // 4 banks, 256 rows, 512 columns
reg  [3:0] open_ = 0;
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], t_ref = 0, t_mrd = 0, t_pin = 0, t_clk = 0, t_dq = 0, t_wr = 0, t_up = 0, t_any = 0;
reg        ready = 0, up = 0;
reg  [1:0] rp = 0;                              // read pipe: CL3
reg [15:0] rd0 = 0, rd1 = 0;
reg  [1:0] m1 = 0, m2 = 0;

initial begin
	dq_o = 16'hxxxx; dq_o_oe = 0;
	for (i = 0; i < 4; i = i + 1) begin t_act[i] = 0; t_pre[i] = 0; row_[i] = 0; end
	for (i = 0; i < (1<<19); i = i + 1) mem[i] = 16'h0000;
end

task bad(input [8*40:1] s); begin
	if (STRICT != 0) begin
		errors = errors + 1;
		if (errors <= 8) $display("CHIP %0s at %0t ps", s, $time);
	end
end endtask

always @(cs_n, ras_n, cas_n, we_n, ba, a, dqm) begin
	t_pin = $time;
	if (t_clk > 0 && $time - t_clk < TIH) bad("hold");
end
always @(dq_i) begin
	t_dq = $time;
	if (t_wr > 0 && $time - t_wr < TIH) bad("hold, write data");
end

integer rel = 0;                                // the pads let go of a word before its hold time is over
always @(dq_i) if (dq_i === 16'hzzzz && STRICT != 0 && t_wr > 0 && $time - t_wr < TIH) begin rel = rel + 1; if (rel <= 3) $display("CHIP released at %0t ps", $time); end

wire [18:0] ad = {ba, row_[ba][7:0], a[8:0]};
always @(posedge clk) begin
	if (t_clk > 0 && $time - t_clk < TCK) bad("tCK");
	t_clk = $time;
	m1 <= dqm; m2 <= m1;
	rp <= {rp[0], 1'b0}; rd1 <= rd0;
	if ($time - t_pin < TIS) bad("setup");
	if (!up && !cs_n && cke) begin up = 1; t_up = $time; end
	if (!cs_n && cke) case ({ras_n, cas_n, we_n})
	3'b111: ;
	3'b011: begin
		if (!ready) bad("ACTIVE before start-up ended");
		if (open_[ba]) bad("ACTIVE to an open bank");
		if ($time < t_pre[ba] + TRP) bad("tRP");
		if (t_act[ba] > 0 && $time < t_act[ba] + TRC) bad("tRC");
		if (t_any > 0 && $time < t_any + TRRD) bad("tRRD");
		if ($time < t_ref + TRFC) bad("tRFC before ACTIVE");
		if ($time < t_mrd + 2 * TCK) bad("tMRD");
		if (^{ba, a} === 1'bx || a[12:8] != 0) bad("row outside the bench");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time; t_any = $time;
	end
	3'b101, 3'b100: begin
		if (!open_[ba]) bad("READ or WRITE to a closed bank");
		if ($time < t_act[ba] + TRCD) bad("tRCD");
		if (a[9]) bad("column bit 9");
		if (we_n) begin
			reads = reads + 1; rp[0] <= 1; rd0 <= mem[ad];
			if (a[10]) begin
				t_pre[ba] = $time + TCK;
				if (t_pre[ba] < t_act[ba] + TRAS) bad("tRAS at the auto precharge");
				open_[ba] = 0;
			end
		end else begin
			writes = writes + 1;
			if (dq_o_oe) bad("a WRITE while the chip drives DQ");
			if ($time - t_dq < TIS) bad("setup, write data");
			t_wr = $time;
			if (^dq_i === 1'bx && dqm != 2'b11) bad("WRITE data not driven");
			if (!dqm[0]) mem[ad][7:0]  = dq_i[7:0];
			if (!dqm[1]) mem[ad][15:8] = dq_i[15:8];
			if (a[10]) begin
				t_pre[ba] = $time + TWR;
				if (t_pre[ba] < t_act[ba] + TRAS) bad("tRAS at the auto precharge");
				open_[ba] = 0;
			end
		end
	end
	3'b010: begin
		if (!ready && $time < t_up + 200000000) bad("a command in the first 200 us");
		for (i = 0; i < 4; i = i + 1) if (a[10] || i == ba) begin
			if (open_[i] && $time < t_act[i] + TRAS) bad("tRAS");
			if (open_[i] && t_wr > 0 && $time < t_wr + TWR) bad("tWR");
			if (open_[i] || a[10]) t_pre[i] = $time;
			open_[i] = 0;
		end
	end
	3'b001: begin
		refreshes = refreshes + 1; if (!ready) init_ref = init_ref + 1;
		if (open_ != 0) bad("REFRESH, a bank open");
		for (i = 0; i < 4; i = i + 1) if ($time < t_pre[i] + TRP) bad("REFRESH, tRP");
		if (t_ref > 0 && $time < t_ref + TRFC) bad("tRFC, REFRESH to REFRESH");
		if (ready && $time - t_ref > TREFI) bad("refresh later than 7.8 us");
		t_ref = $time;
	end
	3'b000: begin
		if (a != 13'h230 || ba != 0) bad("mode: CL3, burst 1, single writes");
		if (init_ref < NREF) bad("mode register before the refreshes");
		if ($time < t_ref + TRFC) bad("tRFC before the mode register");
		ready = 1; t_mrd = $time; t_ref = $time;
	end
	default: bad("a command this core does not use");
	endcase
end

// CL3: the word is there tAC after the second clock that follows the READ, and stays tOH past the third. DQM latency 2.
always @(posedge clk) begin
	if (rp[1]) begin
		dq_o_oe <= #(TAC) 1'b1;
		dq_o    <= #(TOH) 16'hxxxx;
		dq_o    <= #(TAC) (m1 != 0) ? 16'hxxxx : rd1;
	end else begin
		dq_o_oe <= #(TOH) 1'b0;
		dq_o    <= #(TOH) 16'hxxxx;
	end
end
endmodule
