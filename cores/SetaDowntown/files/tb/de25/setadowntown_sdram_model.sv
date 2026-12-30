// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM (x16, 4 banks, 13-bit rows, 10-bit columns) for this port's benches: CL2, bursts of four for reads,
// single writes, and every limit of the data sheet that this controller can break. Outside its valid time a read word is turned over.
`timescale 1ps/1ps
module setadowntown_sdram_model #(
	parameter integer STRICT = 1,          // 0: data only, for the DE10 text, whose board has another chip
	parameter integer PLAIN = 0,           // 1: read data without the pads' times: Verilator holds one pending delayed assignment
	parameter integer DC = 0, DI = 0,      // the way of the clock to the chip, and of a read word back
	parameter integer NREF = 8,            // refreshes wanted before the mode register
	parameter integer TCK2 = 10000, TAC = 8000, TOH = 1800, TIS = 1500, TIH = 1000,
	parameter integer TRCD = 18000, TRP = 18000, TRAS = 42000, TRC = 60000, TRFC = 80000, TWR = 15000,
	parameter integer MB = 24,             // 24: words 0 to 16M (32 MB). 17: rows whose bits 3 to 11 equal bit 12, to keep a run short
	parameter integer TUP = 200000000,     // the wait after power-up
	parameter integer TREFI = 7812500, TCK = 10416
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
wire clk;
assign #(DC) clk = clk_pin;
integer n_run = 0;
integer errors = 0, reads = 0, writes = 0, refreshes = 0, init_ref = 0, i;
reg [15:0] mem [0:(1<<MB)-1];
reg  [3:0] open_ = 0;
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], t_ref = 0, t_mrd = 0, t_pin = 0, t_clk = 0, t_dq = 0, t_wr = 0, t_up = 0, worst_ref = 0;
reg        ready = 0, up = 0;
// the burst that is under way: words left, its place
reg  [2:0] left = 0;
reg  [1:0] r_ba = 0;
reg [12:0] r_row = 0;
reg  [9:0] r_col = 0;
reg  [1:0] dqm_q = 0;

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

// {column bit 9, bank, row, column} is the core's word address (rtl/memory/sdram/sdram.sv); column bit 9 is 0 in the first 32 MB
function [MB-1:0] ad(input [1:0] b, input [12:0] r, input [9:0] c);
	ad = MB == 24 ? {b, r, c[8:0]} : {c[9], b[1:0], r[12], r[2:0], c[8:0], 1'b0} >> 1;
endfunction
function outside(input [12:0] r, input [9:0] c); outside = MB == 24 ? c[9] : r[11:3] != {9{r[12]}}; endfunction

wire cmd = !cs_n && !(ras_n && cas_n && we_n);
reg [15:0] word; reg r_v = 0;
always @(posedge clk) begin
	if (t_clk > 0 && $time - t_clk < TCK2) bad("tCK at CL2");
	t_clk = $time;
	r_v = left != 0;
	if (left != 0) begin
		word = mem[ad(r_ba, r_row, r_col)]; if (dqm_q != 0) word = ~word;
		r_col[1:0] = r_col[1:0] + 2'd1; left = left - 3'd1;
	end
	dqm_q = dqm;
	if ($time - t_pin < TIS) bad("setup");
	if (!cke) bad("CKE low");
	if (!up && !cs_n) begin up = 1; t_up = $time; end
	if (ready && t_ref > 0 && $time - t_ref > worst_ref) worst_ref = $time - t_ref;
	if (cmd) case ({ras_n, cas_n, we_n})
	3'b011: begin
		if (!ready) bad("ACTIVE before start-up ended");
		if (open_[ba]) bad("ACTIVE to an open bank");
		if ($time < t_pre[ba] + TRP) bad("tRP");
		if (t_act[ba] > 0 && $time < t_act[ba] + TRC) bad("tRC");
		if ($time < t_ref + TRFC) bad("tRFC before ACTIVE");
		if ($time < t_mrd + 2 * TCK2) bad("tMRD");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time;
	end
	3'b101, 3'b100: begin
		if (!open_[ba]) bad("READ or WRITE to a closed bank");
		if ($time < t_act[ba] + TRCD) bad("tRCD");
		if (outside(row_[ba], a[9:0])) bad("outside the words of the bench");
		if (left != 0) bad("a command that cuts a burst");
		if (we_n) begin
			reads = reads + 1; left = 4; r_ba = ba; r_row = row_[ba]; r_col = a[9:0];
			if (dq_i_oe) bad("the controller drives DQ at a READ");
			if (dqm != 0) bad("a READ with a mask");
			t_pre[ba] = $time + 4 * TCK;            // burst of four: one clock before the last word at CL2
		end else begin
			writes = writes + 1;
			if (!dq_i_oe) bad("WRITE data not driven");
			if (dq_o_oe) bad("a WRITE while the chip drives DQ");
			if ($time - t_dq < TIS) bad("setup, write data");
			t_wr = $time;
			if (!dqm[0]) mem[ad(ba, row_[ba], a[9:0])][7:0] = dq_i[7:0];
			if (!dqm[1]) mem[ad(ba, row_[ba], a[9:0])][15:8] = dq_i[15:8];
			t_pre[ba] = $time + TWR;
		end
		if (!a[10]) bad("a READ or WRITE without auto precharge");
		if (t_pre[ba] < t_act[ba] + TRAS) bad("tRAS at the auto precharge");
		open_[ba] = 0;
	end
	3'b010: begin
		if (!ready && $time < t_up + TUP) bad("a command in the first 200 us");
		if (!a[10]) bad("PRECHARGE of one bank");
		open_ = 0; for (i = 0; i < 4; i = i + 1) t_pre[i] = $time;
	end
	3'b001: begin
		if (!ready && $time < t_up + TUP) bad("a command in the first 200 us");
		refreshes = refreshes + 1; if (!ready) init_ref = init_ref + 1;
		if (open_ != 0) bad("REFRESH, a bank open");
		for (i = 0; i < 4; i = i + 1) if ($time < t_pre[i] + TRP) bad("REFRESH, tRP");
		if (t_ref > 0 && $time < t_ref + TRFC) bad("tRFC, REFRESH to REFRESH");
		// 8192 in 64 ms, each at most one place late; the first comes a full count after the start-up
		if (ready) begin n_run = n_run + 1; if ($time - t_mrd > (n_run + 1) * TREFI) bad("refreshes fall behind 7.8 us"); end
		t_ref = $time;
	end
	3'b000: begin
		if (a != 13'h222 || ba != 0) bad("mode: CL2, burst 4, single writes");
		if (init_ref < NREF) bad("mode register before the refreshes");
		if ($time < t_ref + TRFC) bad("tRFC before the mode register");
		ready = 1; init_ref = 0; t_mrd = $time;
	end
	default: bad("a command this core does not use");
	endcase
end

// CL2: the first word is there tAC after the clock that follows the READ, each stays tOH past the next clock. DQM has latency 2.
generate if (PLAIN == 0) begin : g_real
	always @(posedge clk) begin
		#0;
		if (r_v) begin
			dq_o_oe <= #(TAC + DI) 1'b1;
			dq_o <= #(TOH + DI) ~dq_o;
			dq_o <= #(TAC + DI) word;
		end else begin
			dq_o_oe <= #(TOH + DI) 1'b0;
			dq_o <= #(TOH + DI) ~dq_o;
		end
	end
end else begin : g_plain
	reg p_v = 0; reg [15:0] p_d = 0;
	always @(negedge clk) begin p_v <= r_v; p_d <= word; dq_o_oe <= #1000 r_v; dq_o <= #1000 r_v ? word : ~dq_o; end
end endgenerate
endmodule
