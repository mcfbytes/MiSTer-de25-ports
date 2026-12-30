// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM (x16, 4 banks, 13-bit rows) for this port's bench: CL2, burst 2, burst writes, and every
// limit of the data sheet that this controller can break. +/- outside its valid time a read word is turned over, not Z.
`timescale 1ps/1ps
module toaplan1_sdram_model #(
	parameter integer STRICT = 1,          // 0: data only, for the DE10 text, whose board has another chip
	parameter integer KEEP = 0,            // 1: the bus holds the last word until the next, as an idle bus without a load can
	parameter integer DC = 0, DI = 0,      // the way of the clock to the chip, and of a read word back
	parameter integer NREF = 8,            // refreshes wanted before the mode register
	parameter integer TCK2 = 10000, TAC = 8000, TOH = 1800, TIS = 1500, TIH = 1000,
	parameter integer TRCD = 18000, TRP = 18000, TRAS = 42000, TRC = 60000, TRFC = 80000, TWR = 15000,
	parameter integer TREFI = 7812500, TCK = 14286, TRRD = 12000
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
reg [15:0] mem [0:(1<<15)-1];              // {bank, row[3:0], column[8:0]}: the bench keeps to 16 rows a bank
time       t_any = 0;
reg  [3:0] open_ = 0;
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], t_ref = 0, t_mrd = 0, t_pin = 0, t_clk = 0, t_dq = 0, t_wr = 0, t_up = 0, worst_ref = 0;
reg        ready = 0, up = 0, r_v = 0;
reg [15:0] r_d = 0;
reg [14:0] b_ad = 0;                       // the rest of a burst: its next word, and how many are left
reg        b_n = 0, b_w = 0, b_ap = 0;
reg  [1:0] b_ba = 0;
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

integer rel = 0;                                // the pads let go of a word before its hold time is over
always @(negedge dq_i_oe) if (STRICT != 0 && t_wr > 0 && $time - t_wr < TIH) begin rel = rel + 1; if (rel <= 3) $display("CHIP released at %0t ps", $time); end

wire [14:0] ad = {ba, row_[ba][3:0], a[8:0]};
wire        cmd = !cs_n && !(ras_n && cas_n && we_n);
always @(posedge clk) begin
	if (t_clk > 0 && $time - t_clk < TCK2) bad("tCK at CL2");
	t_clk = $time;
	r_v <= b_n && !b_w; if (b_n) begin
		b_n <= 0;
		if (!b_w) r_d <= mem[b_ad];
		else begin
			if (!dq_i_oe) bad("the second WRITE word not driven");
			if ($time - t_dq < TIS) bad("setup, write data");
			t_wr = $time; mem[b_ad] = dq_i; if (b_ap) t_pre[b_ba] = $time + TWR;
		end
	end
	dqm_q <= dqm;
	if ($time - t_pin < TIS) bad("setup");
	if (cmd && !cke) bad("a command with CKE low");
	if (!up && !cs_n) begin up = 1; t_up = $time; end
	if (ready && t_ref > 0 && $time - t_ref > worst_ref) worst_ref = $time - t_ref;
	if (cmd) case ({ras_n, cas_n, we_n})
	3'b011: begin
		if (!ready) bad("ACTIVE before start-up ended");
		if (open_[ba]) bad("ACTIVE to an open bank");
		if ($time < t_pre[ba] + TRP) bad("tRP");
		if (t_act[ba] > 0 && $time < t_act[ba] + TRC) bad("tRC");
		if ($time < t_ref + TRFC) bad("tRFC before ACTIVE");
		if ($time < t_mrd + 2 * TCK) bad("tMRD");
		if (t_any > 0 && $time < t_any + TRRD) bad("tRRD");
		t_any = $time;
		if (a[12:4] != 0) bad("outside the bench rows");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time;
	end
	3'b101, 3'b100: begin
		if (!open_[ba]) bad("READ or WRITE to a closed bank");
		if ($time < t_act[ba] + TRCD) bad("tRCD");
		if (a[9]) bad("column bit 9");
		if (a[0]) bad("odd column");
		if (b_n) bad("a command inside a burst");
		b_n <= 1; b_w <= !we_n; b_ap <= a[10]; b_ba <= ba; b_ad <= {ad[14:1], !ad[0]};
		if (we_n) begin
			reads = reads + 1; r_v <= 1; r_d <= mem[ad];
			if (dq_i_oe) bad("the controller drives DQ at a READ");
			if (a[10]) t_pre[ba] = $time + 2 * TCK;
		end else begin
			writes = writes + 1;
			if (!dq_i_oe) bad("WRITE data not driven");
			if (dq_o_oe) bad("a WRITE while the chip drives DQ");
			if ($time - t_dq < TIS) bad("setup, write data");
			if (dqm != 0) bad("a masked WRITE");
			t_wr = $time;
			mem[ad] = dq_i;
			if (a[10]) t_pre[ba] = $time + TCK + TWR;
		end
		if (!a[10]) bad("no auto precharge");
		else begin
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
