// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM (x16, 4 banks, 13-bit rows) for the MCR3 cores' rtl/sdram.sv: CL2, burst 2, bank pairs
// interleaved, single byte-masked writes, refresh in running. It checks every limit of the data sheet that this controller can
// break, and the interval between refreshes. A read word is turned over outside its valid time, and where DQM masks it.
`timescale 1ps/1ps
module mcr3_sdram_model #(
	parameter integer STRICT = 1,          // 0: data only, for the DE10 text, whose board has another chip
	parameter integer DC = 0, DI = 0,      // the way of the clock to the chip, and of a read word back
	parameter integer NREF = 8,            // refreshes wanted before the mode register
	parameter integer TCK2 = 10000, TAC = 8000, TOH = 1800, THZ = 8000, TIS = 1500, TIH = 1000,
	parameter integer TRCD = 18000, TRP = 18000, TRAS = 42000, TRC = 60000, TRRD = 12000, TRFC = 80000, TWR = 15000,
	parameter integer TREFI = 7812500,     // 64 ms for 8192 rows
	parameter integer TCK = 12500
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
time    ref_max = 0;                       // the longest interval between two refreshes
reg [15:0] mem [0:(1<<24)-1];              // {row, bank, column without its bit 9}: 32 MB
reg  [3:0] open_ = 0;
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], t_anyact = 0, t_ref = 0, t_mrd = 0, t_pin = 0, t_clk = 0, t_dq = 0, t_wr = 0, t_up = 0, t_ready = 0;
reg        ready = 0, up = 0, r_v = 0;
reg [15:0] r_d = 0;
reg  [1:0] r_m = 0;
reg [23:0] b_ad = 0;
reg        b_n = 0, hold_o = 0;            // hold_o: the chip may still be driving its pins

initial begin
	dq_o = 0; dq_o_oe = 0;
	for (i = 0; i < 4; i = i + 1) begin t_act[i] = 0; t_pre[i] = 0; row_[i] = 0; end
end

task bad(input [8*48:1] s); begin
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
always @(posedge hold_o, posedge dq_i_oe) if (hold_o && dq_i_oe) bad("both sides drive DQ");

wire [23:0] ad = {row_[ba], ba, a[8:0]};
wire        cmd = !cs_n && !(ras_n && cas_n && we_n);
always @(posedge clk) begin
	if (t_clk > 0 && $time - t_clk < TCK2) bad("tCK at CL2");
	t_clk = $time;
	r_v <= b_n; r_m <= dqm; if (b_n) begin r_d <= mem[b_ad]; b_n <= 0; end
	if ($time - t_pin < TIS) bad("setup");
	if (!cke) bad("CKE low");
	if (!up && !cs_n) begin up = 1; t_up = $time; end
	if (ready && $time - t_ref > TREFI && $time - t_ref <= TREFI + TCK) bad("no refresh for 7.8 us");
	if (cmd) case ({ras_n, cas_n, we_n})
	3'b011: begin
		if (!ready) bad("ACTIVE before start-up ended");
		if (open_[ba]) bad("ACTIVE to an open bank");
		if ($time < t_pre[ba] + TRP) bad("tRP");
		if (t_act[ba] > 0 && $time < t_act[ba] + TRC) bad("tRC");
		if (t_anyact > 0 && $time < t_anyact + TRRD) bad("tRRD");
		if ($time < t_ref + TRFC) bad("tRFC before ACTIVE");
		if ($time < t_mrd + 2 * TCK2) bad("tMRD");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time; t_anyact = $time;
	end
	3'b101, 3'b100: begin
		if (!open_[ba]) bad("READ or WRITE to a closed bank");
		if ($time < t_act[ba] + TRCD) bad("tRCD");
		if (a[9]) bad("column bit 9");
		if (b_n) bad("a command inside a burst");
		if (we_n) begin
			reads = reads + 1; r_v <= 1; r_d <= mem[ad]; b_ad <= ad ^ 24'd1; b_n <= 1;
			if (dqm != 0) bad("a masked READ");
			if (dq_i_oe) bad("the controller drives DQ at a READ");
			if (a[10]) t_pre[ba] = $time + 2 * TCK;
		end else begin
			writes = writes + 1;
			if (!dq_i_oe) bad("WRITE data not driven");
			if ($time - t_dq < TIS) bad("setup, write data");
			t_wr = $time;
			if (!dqm[0]) mem[ad][7:0]  = dq_i[7:0];
			if (!dqm[1]) mem[ad][15:8] = dq_i[15:8];
			if (a[10]) t_pre[ba] = $time + ((TWR + TCK - 1) / TCK) * TCK;   // on a clock edge
		end
		if (!a[10]) bad("no auto precharge");
		if (t_pre[ba] < t_act[ba] + TRAS) bad("tRAS at the auto precharge");
		open_[ba] = 0;
	end
	3'b010: begin
		if ($time < t_up + 200000000) bad("a command in the first 200 us");
		if (!a[10]) bad("PRECHARGE of one bank only");
		open_ = 0; for (i = 0; i < 4; i = i + 1) t_pre[i] = $time;
	end
	3'b001: begin
		if ($time < t_up + 200000000) bad("a REFRESH in the first 200 us");
		init_ref = init_ref + 1; if (ready) refreshes = refreshes + 1;
		if (open_ != 0) bad("REFRESH, a bank open");
		for (i = 0; i < 4; i = i + 1) if ($time < t_pre[i] + TRP) bad("REFRESH, tRP");
		if (t_ref > 0 && $time < t_ref + TRFC) bad("tRFC, REFRESH to REFRESH");
		if (ready && $time - t_ref > ref_max) ref_max = $time - t_ref;
		t_ref = $time;
	end
	3'b000: begin
		if (a != 13'h221 || ba != 0) bad("mode: CL2, burst 2, single writes");
		if (open_ != 0) bad("mode register, a bank open");
		if (init_ref < NREF) bad("mode register before the refreshes");
		if ($time < t_ref + TRFC) bad("tRFC before the mode register");
		ready = 1; init_ref = 0; t_mrd = $time;
	end
	default: bad("a command this controller does not use");
	endcase
end

// CL2: the word is there tAC after the clock that follows the READ and stays tOH past the next one. DQM hides the word of two
// clocks later. The chip's drivers let go tHZ after the clock that ends the burst.
always @(posedge clk) begin
	if (r_v) begin
		hold_o  <= #(1000) 1'b1;
		dq_o_oe <= #(TAC + DI) 1'b1;
		dq_o <= #(TOH + DI) ~dq_o;
		dq_o <= #(TAC + DI) {r_m[1] ? ~r_d[15:8] : r_d[15:8], r_m[0] ? ~r_d[7:0] : r_d[7:0]};
	end else begin
		hold_o  <= #(THZ) 1'b0;
		dq_o_oe <= #(TOH + DI) 1'b0;
		dq_o <= #(TOH + DI) ~dq_o;
	end
end
endmodule
