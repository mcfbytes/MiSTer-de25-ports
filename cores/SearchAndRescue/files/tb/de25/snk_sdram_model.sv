// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM (x16, 4 banks, 13-bit rows, 10-bit columns) for this port's benches: CL2, burst 2 both ways, and every
// limit of the data sheet that this controller can break. +/- outside its valid time a read word is turned over, not Z.
`timescale 1ps/1ps
module snk_sdram_model #(
	parameter integer STRICT = 1,          // 0: data only, for the DE10 text, whose board has another chip
	parameter integer KEEP = 0,            // 1: the bus holds the last word until the next, as an idle bus without a load can
	parameter integer DC = 0, DI = 0,      // the way of the clock to the chip, and of a read word back
	parameter integer NREF = 8,            // refreshes wanted before the mode register
	parameter integer TCK2 = 10000, TAC = 8000, TOH = 1800, TIS = 1500, TIH = 1000,
	parameter integer TRCD = 18000, TRP = 18000, TRAS = 42000, TRC = 60000, TRFC = 80000, TWR = 15000,
	parameter integer TREFI = 7812500, TCK = 13888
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
integer errors = 0, reads = 0, writes = 0, refreshes = 0, init_ref = 0, i;
reg [15:0] mem [0:(1<<22)-1];              // bank 0, 8 MB: the cores' images are smaller
reg  [3:0] open_ = 0;
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], t_ref = 0, t_mrd = 0, t_pin = 0, t_clk = 0, t_dq = 0, t_wr = 0, t_up = 0, worst_ref = 0;
reg        ready = 0, up = 0, r_v = 0;
reg [15:0] r_d = 0;
reg [21:0] b_ad = 0;                       // the rest of a burst: its next word, and how many are left
reg        b_n = 0, w_n = 0;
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

wire [21:0] ad = {row_[ba][12:0], a[8:0]};   // column bit 9 is 0 in this core; checked below
wire        cmd = !cs_n && !(ras_n && cas_n && we_n);
always @(posedge clk) begin
	if (t_clk > 0 && $time - t_clk < TCK2) bad("tCK at CL2");
	t_clk = $time;
	r_v <= b_n != 0; if (b_n != 0) begin r_d <= mem[b_ad]; b_n <= 0; end
	// the second word of a WRITE
	w_n <= 0;
	if (w_n) begin
		if (!dq_i_oe) bad("WRITE data not driven, word 2");
		if ($time - t_dq < TIS) bad("setup, write data");
		if (cmd) bad("a command inside a WRITE's burst");
		t_wr = $time; mem[b_ad] = dq_i;
	end
	dqm_q <= dqm;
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
		if (ba != 0) bad("outside the 8 MB of the bench");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time;
	end
	3'b101, 3'b100: begin
		if (!open_[ba]) bad("READ or WRITE to a closed bank");
		if ($time < t_act[ba] + TRCD) bad("tRCD");
		if (a[9]) bad("column bit 9");
		if (we_n) begin
			reads = reads + 1; r_v <= 1; r_d <= mem[ad]; b_ad <= ad ^ 22'd1; b_n <= 1;
			if (b_n != 0 || w_n) bad("a READ inside a burst");
			if (dq_i_oe) bad("the controller drives DQ at a READ");
			if (a[10]) t_pre[ba] = $time + 2 * TCK;
		end else begin
			writes = writes + 1;
			if (b_n != 0) bad("a WRITE inside a burst");
			if (!dq_i_oe) bad("WRITE data not driven");
			if (dq_o_oe) bad("a WRITE while the chip drives DQ");
			if ($time - t_dq < TIS) bad("setup, write data");
			if (dqm != 0) bad("a masked WRITE");
			t_wr = $time;
			mem[ad] = dq_i; b_ad <= ad ^ 22'd1; w_n <= 1;
			if (a[10]) t_pre[ba] = $time + TCK + TWR;
			else bad("a WRITE without auto precharge");
		end
		if (a[10]) begin
			if (t_pre[ba] < t_act[ba] + TRAS) bad("tRAS at the auto precharge");
			open_[ba] = 0;
		end
	end
	3'b010: begin
		if (!ready && $time < t_up + 200000000) bad("a command in the first 200 us");
		open_ = 0; for (i = 0; i < 4; i = i + 1) t_pre[i] = $time;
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
		if (a != 13'h021 || ba != 0) bad("mode: CL2, burst 2");
		if (init_ref < NREF) bad("mode register before the refreshes");
		if ($time < t_ref + TRFC) bad("tRFC before the mode register");
		ready = 1; init_ref = 0; t_mrd = $time;
	end
	default: bad("a command this core does not use");
	endcase
end

// CL2: the word is there tAC after the clock that follows the READ and stays tOH past the next one. DQM has latency 2.
always @(posedge clk) begin
	if (r_v) begin
		dq_o_oe <= #(TAC + DI) 1'b1;
		if (KEEP == 0) dq_o <= #(TOH + DI) ~dq_o;
		dq_o <= #(TAC + DI) (dqm_q != 0) ? ~r_d : r_d;
	end else begin
		dq_o_oe <= #(TOH + DI) KEEP != 0;
		if (KEEP == 0) dq_o <= #(TOH + DI) ~dq_o;
	end
end
endmodule
