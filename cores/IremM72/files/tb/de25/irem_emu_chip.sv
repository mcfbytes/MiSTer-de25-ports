// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-6 as the emu bench needs it: CL and burst length as parameters, single writes, and every limit of the data
// sheet that a controller can break. Outside its valid time a read word is X (in Verilator, which has none: turned over).
`timescale 1ps/1ps
module irem_emu_chip #(
	parameter integer STRICT = 1,               // 0: data only, for the DE10 text, whose board has another chip
	parameter integer CL = 2, BL = 4, RB = 13,  // RB: row bits that are kept
	parameter integer NREF = 8,
	parameter integer TCK = CL == 2 ? 10000 : 6000, TAC = CL == 2 ? 8000 : 5500, TOH = 2500, TIS = 1500, TIH = 1000,
	parameter integer TRCD = 18000, TRP = 18000, TRAS = 42000, TRC = 60000, TRFC = 80000, TRRD = 12000, TWR = 15000,
	parameter integer TREFI = 7812500
)
(
	input  wire        clk, cke, cs_n, ras_n, cas_n, we_n,
	input  wire  [1:0] ba,
	input  wire [12:0] a,
	input  wire  [1:0] dqm,
	input  wire [15:0] dq_i,
	input  wire        dq_i_oe,
	output reg  [15:0] dq_o,
	output reg         dq_o_oe
);
integer nr = 0; time ring [0:8191];
integer errors = 0, reads = 0, writes = 0, refreshes = 0, init_ref = 0, i, k;
reg [15:0] mem [0:(1<<(11+RB))-1];
reg  [3:0] open_ = 0;
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], t_ref = 0, t_mrd = 0, t_pin = 0, t_clk = 0, t_dq = 0, t_wr = 0, t_up = 0, t_any = 0, per = 0;
reg        ready = 0, up = 0;
reg  [9:0] due = 0;                             // bit n: a read word belongs to the n-th clock from now
reg [15:0] due_d [0:10];
reg  [1:0] m1 = 0, m2 = 0;

initial begin
	dq_o = 0; dq_o_oe = 0;
	for (i = 0; i < 4; i = i + 1) begin t_act[i] = 0; t_pre[i] = 0; row_[i] = 0; end
	for (i = 0; i < (1<<(11+RB)); i = i + 1) mem[i] = 16'h0000;
end

task automatic bad(input string s); begin
	if (STRICT != 0) begin
		errors = errors + 1;
		if (errors <= 8) $display("CHIP %s at %0t ps", s, $time);
	end
end endtask

always @(cs_n, ras_n, cas_n, we_n, ba, a, dqm) begin
	t_pin = $time;
	if (init_ref > 0 && $time - t_clk < TIH) bad("hold");
end
integer rel = 0;                                // the pads let go of a word before its hold time is over
always @(dq_i, dq_i_oe) begin
	t_dq = $time;
	if (t_wr > 0 && $time - t_wr < TIH) begin
		if (dq_i_oe) bad("hold, write data");
		else if (STRICT != 0) begin errors = errors + 1; rel = rel + 1; if (rel <= 3) $display("CHIP released at %0t ps", $time); end
	end
end

wire [10+RB:0] ad = {ba, row_[ba][RB-1:0], a[8:0]};
always @(posedge clk) begin
	if (t_clk > 0) begin per = $time - t_clk; if (per < TCK) bad("tCK"); end
	t_clk = $time;
	due = due >> 1; for (k = 0; k < 10; k = k + 1) due_d[k] = due_d[k+1];
	m2 = m1; m1 = dqm;
	if ($time - t_pin < TIS) bad("setup");
	if (!up) begin up = 1; t_up = $time; end
	if (!cke) bad("CKE low");
	if (!cs_n) case ({ras_n, cas_n, we_n})
	3'b111: ;
	3'b011: begin
		if (!ready) bad("ACTIVE before start-up ended");
		if (open_[ba]) bad("ACTIVE to an open bank");
		if (t_pre[ba] > 0 && $time < t_pre[ba] + TRP) bad("tRP");
		if (t_act[ba] > 0 && $time < t_act[ba] + TRC) bad("tRC");
		if (t_any > 0 && $time < t_any + TRRD) bad("tRRD");
		if ($time < t_ref + TRFC) bad("tRFC before ACTIVE");
		if ($time < t_mrd + 2 * TCK) bad("tMRD");
		if (^{ba, a} === 1'bx || (a >> RB) != 0) bad("row outside the bench");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time; t_any = $time;
	end
	3'b101, 3'b100: begin
		if (!open_[ba]) bad("READ or WRITE to a closed bank");
		if ($time < t_act[ba] + TRCD) bad("tRCD");
		if (a[9]) bad("column bit 9");
		if ((due >> CL) != 0) bad("a READ or WRITE inside a burst");
		if (we_n) begin
			reads = reads + 1;
			if (dq_i_oe) bad("the controller drives DQ at a READ");
			for (k = 0; k < BL; k = k + 1) begin due[CL+k] = 1; due_d[CL+k] = mem[(ad & ~(BL-1)) | ((ad + k) & (BL-1))]; end
			if (a[10]) begin
				t_pre[ba] = $time + BL * per;
				if (t_pre[ba] < t_act[ba] + TRAS) bad("tRAS at the auto precharge");
				open_[ba] = 0;
			end
		end else begin
			writes = writes + 1;
			if (dq_o_oe || due != 0) bad("a WRITE while the chip drives DQ");
			if ($time - t_dq < TIS) bad("setup, write data");
			t_wr = $time;
			if (!dq_i_oe || (^dq_i === 1'bx && dqm != 2'b11)) bad("WRITE data not driven");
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
		if (due >> 1 != 0) bad("a PRECHARGE inside a burst");
		for (i = 0; i < 4; i = i + 1) if (a[10] || i == ba) begin
			if (open_[i] && $time < t_act[i] + TRAS) bad("tRAS");
			if (open_[i] && t_wr > 0 && $time < t_wr + TWR) bad("tWR");
			if (open_[i] || a[10]) t_pre[i] = $time;
			open_[i] = 0;
		end
	end
	3'b001: begin
		refreshes = refreshes + 1; if (!ready) init_ref = init_ref + 1;
		if (!ready && $time < t_up + 200000000) bad("a command in the first 200 us");
		if (open_ != 0) bad("REFRESH, a bank open");
		for (i = 0; i < 4; i = i + 1) if (t_pre[i] > 0 && $time < t_pre[i] + TRP) bad("REFRESH, tRP");
		if (t_ref > 0 && $time < t_ref + TRFC) bad("tRFC, REFRESH to REFRESH");
		if (ready && $time - t_ref > 4 * TREFI) bad("no refresh in 31 us");                       // a change of rate parks the controller for up to 16 us
		if (ready) begin                                                                         // the chip's limit: 8192 refreshes in any 64 ms
			if (nr >= 8192 && $time - ring[nr % 8192] > 64000000000) bad("fewer than 8192 refreshes in 64 ms");
			ring[nr % 8192] = $time; nr = nr + 1;
		end
		t_ref = $time;
	end
	3'b000: begin
		if (a != (13'h200 | (CL << 4) | $clog2(BL)) || ba != 0) bad("mode register");
		if (init_ref < NREF) bad("mode register before the refreshes");
		if ($time < t_ref + TRFC) bad("tRFC before the mode register");
		ready = 1; t_mrd = $time; t_ref = $time;
	end
	default: bad("a command this core does not use");
	endcase
	// the word of the n-th clock is there tAC after the clock before it and stays tOH past its own; DQM masks it two clocks later
	if (due[1]) begin
		dq_o_oe <= #(TAC) 1'b1;
`ifdef VERILATOR
		dq_o    <= #(TOH) ~dq_o;
		dq_o    <= #(TAC) (m1 != 0) ? ~due_d[1] : due_d[1];
`else
		dq_o    <= #(TOH) 16'hxxxx;
		dq_o    <= #(TAC) (m1 != 0) ? 16'hxxxx : due_d[1];
`endif
	end else begin
		dq_o_oe <= #(TOH) 1'b0;
`ifdef VERILATOR
		dq_o    <= #(TOH) ~dq_o;
`else
		dq_o    <= #(TOH) 16'hxxxx;
`endif
	end
end
endmodule
