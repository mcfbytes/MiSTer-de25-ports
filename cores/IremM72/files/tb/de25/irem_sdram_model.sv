// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM for rtl/sdram.sv: CL3, sequential bursts of 4, single writes, and every limit of the data sheet
// that this controller can break. Outside its valid time a read word is turned over, not Z.
`timescale 1ps/1ps
module irem_sdram_model #(
	parameter integer STRICT = 1,          // 0: data only, for the DE10 text, whose board has another chip
	parameter integer DC = 0, DI = 0,      // the way of the clock to the chip, and of a read word back
	parameter integer TCK3 = 6000, TAC = 5400, TOH = 2500, TIS = 1500, TIH = 1000,
	parameter integer TRCD = 18000, TRP = 18000, TRAS = 42000, TRC = 60000, TRRD = 12000, TRFC = 80000, TWR = 15000,
	parameter integer TUP = 200000000, NREF = 8
)
(
	input  wire        clk_pin, cke, cs_n, ras_n, cas_n, we_n,
	input  wire  [1:0] ba,
	input  wire [12:0] a,
	input  wire  [1:0] dqm,
	input  wire [15:0] dq_i,
	input  wire        dq_i_oe,
	output reg  [15:0] dq_o,
	output reg         dq_o_oe
);
integer TCK = 10416;                       // the clock's period, measured: the rate changes in play
wire clk;
assign #(DC) clk = clk_pin;
integer errors = 0, reads = 0, writes = 0, refreshes = 0, init_ref = 0, i;
reg [15:0] mem [0:(1<<18)-1];              // {bank, row[12], row[5:0], column}: the bench's addresses
reg  [3:0] open_ = 0;
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], t_anyact = 0, t_ref = 0, t_refprev = 0, t_mrd = 0, t_pin = 0, t_clk = 0, t_dq = 0, t_wr = 0;
reg        ready = 0;
reg  [7:0] due = 0;                        // bit n: a read word due n clocks from now
reg [15:0] due_d [0:7];
reg  [1:0] dqm_2 = 0;

initial begin
	dq_o = 0; dq_o_oe = 0;
	for (i = 0; i < 4; i = i + 1) begin t_act[i] = 0; t_pre[i] = 0; row_[i] = 0; end
end

task bad(input [8*40:1] s); begin
	if (STRICT != 0) begin
		errors = errors + 1;
		if (errors <= 12) $display("CHIP %0s at %0t ps", s, $time);
	end
end endtask

always @(cs_n, ras_n, cas_n, we_n, ba, a, dqm) begin
	t_pin = $time;
	if (t_clk > 0 && $time - t_clk < TIH) bad("hold");
end
always @(dq_i, dq_i_oe) begin
	t_dq = $time;
	if (t_wr > 0 && $time - t_wr < TIH) bad("hold, write data");
end

integer rel = 0;                                // the pads let go of a word before its hold time is over
always @(negedge dq_i_oe) if (STRICT != 0 && t_wr > 0 && $time - t_wr < TIH) begin rel = rel + 1; if (rel <= 3) $display("CHIP released at %0t ps", $time); end

wire [17:0] ad = {ba, row_[ba][12], row_[ba][5:0], a[8:0]};
wire        cmd = !cs_n && !(ras_n && cas_n && we_n);
integer k;
always @(posedge clk) begin
	if (t_clk > 0 && $time - t_clk < TCK3) bad("tCK at CL3");
	if (t_clk > 0 && $time - t_clk < 12000) TCK = $time - t_clk;
	t_clk = $time;
	due = due >> 1; for (k = 0; k < 7; k = k + 1) due_d[k] = due_d[k+1];
	if ($time - t_pin < TIS && !cs_n) bad("setup");
	if (!cke) bad("CKE low");
	if (cmd) case ({ras_n, cas_n, we_n})
	3'b011: begin
		if (!ready) bad("ACTIVE before start-up ended");
		if (open_[ba]) bad("ACTIVE to an open bank");
		if ($time < t_pre[ba] + TRP) bad("tRP");
		if (t_act[ba] > 0 && $time < t_act[ba] + TRC) bad("tRC");
		if (t_anyact > 0 && $time < t_anyact + TRRD) bad("tRRD");
		if (t_ref > 0 && $time < t_ref + TRFC) bad("tRFC before ACTIVE");
		if ($time < t_mrd + 2 * TCK) bad("tMRD");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time; t_anyact = $time;
	end
	3'b101, 3'b100: begin
		if (!open_[ba]) bad("READ or WRITE to a closed bank");
		if ($time < t_act[ba] + TRCD) bad("tRCD");
		if (a[9]) bad("column bit 9");
		if (we_n) begin
			reads = reads + 1;
			if (dq_i_oe) bad("the controller drives DQ at a READ");
			if (|due[7:2]) bad("a READ inside a burst");
			for (k = 0; k < 4; k = k + 1) begin due[2+k] = 1; due_d[2+k] = mem[{ad[17:2], ad[1:0] + k[1:0]}]; end
			if (a[10]) t_pre[ba] = $time + 4 * TCK;
		end else begin
			writes = writes + 1;
			if (!dq_i_oe) bad("WRITE data not driven");
			if (dq_o_oe || |due) bad("a WRITE while the chip drives DQ");
			if ($time - t_dq < TIS) bad("setup, write data");
			t_wr = $time;
			if (!dqm[0]) mem[ad][7:0] = dq_i[7:0];
			if (!dqm[1]) mem[ad][15:8] = dq_i[15:8];
			if (a[10]) t_pre[ba] = $time + ((TWR + TCK - 1) / TCK) * TCK;
		end
		if (!a[10]) bad("no auto precharge");
		if (t_pre[ba] < t_act[ba] + TRAS) bad("tRAS at the auto precharge");
		open_[ba] = 0;
	end
	3'b010: begin
		if ($time < TUP) bad("a command in the first 200 us");
		open_ = 0; for (i = 0; i < 4; i = i + 1) t_pre[i] = $time;
	end
	3'b001: begin
		init_ref = init_ref + 1; refreshes = refreshes + 1;
		if (open_ != 0) bad("REFRESH, a bank open");
		for (i = 0; i < 4; i = i + 1) if ($time < t_pre[i] + TRP) bad("REFRESH, tRP");
		if (t_ref > 0 && $time < t_ref + TRFC) bad("tRFC, REFRESH to REFRESH");
		t_ref = $time;
	end
	3'b000: begin
		if (a != 13'h232 || ba != 0) bad("mode: CL3, burst 4, single writes");
		if (init_ref < NREF) bad("mode register before the refreshes");
		if (t_ref > 0 && $time < t_ref + TRFC) bad("tRFC before the mode register");
		ready = 1; t_mrd = $time;
	end
	default: bad("a command this controller does not use");
	endcase
	// DQM masks a read word two clocks later
	if (due[0] && dqm_2 != 0) bad("a read word masked by DQM");
	dqm_2 = dqm;
	// the word is there tAC after the clock before its own and stays tOH past that one
	if (due[0]) begin
		dq_o_oe <= #(TAC + DI) 1'b1;
		dq_o <= #(TOH + DI) ~dq_o;
		dq_o <= #(TAC + DI) due_d[0];
	end else begin
		dq_o_oe <= #(TOH + DI) 1'b0;
		dq_o <= #(TOH + DI) ~dq_o;
	end
end
endmodule
