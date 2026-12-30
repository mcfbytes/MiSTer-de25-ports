// SPDX-License-Identifier: GPL-3.0-or-later
// One IS42VM16320G-6 (x16, 4 banks) for this port's bench: CL3, burst 4, single writes, and the data sheet's limits.
// A read word is turned over outside its valid time. Rows are folded to 6 bits to keep the array small.
`timescale 1ps/1ps
module taito_sdram_model #(
	parameter integer STRICT = 1, DI = 0, TCK = 9368,
	parameter integer TAC = 5500, TOH = 2500, TIS = 1500, TIH = 800, NREF = 8,
	parameter integer TRCD = 18000, TRP = 18000, TRAS = 42000, TRC = 60000, TRFC = 80000, TRRD = 12000,
	parameter integer TWR = 15000, TDAL = 30000, TREFI = 7812500
)
(
	input  wire        clk, cs_n, ras_n, cas_n, we_n,
	input  wire  [1:0] ba,
	input  wire [12:0] a,
	input  wire  [1:0] dqm,
	input  wire [15:0] dq_i,
	input  wire        dq_i_oe,
	output reg  [15:0] dq_o,
	output reg         dq_o_oe
);
integer errors = 0, reads = 0, writes = 0, refreshes = 0, init_ref = 0, i;
reg [15:0] mem [0:(1<<18)-1];              // {bank, row[5:0], column}
reg  [3:0] open_ = 0;
reg [12:0] row_ [0:3];
time       t_act [0:3], t_rdy [0:3], t_any = 0, t_ref = 0, t_mrd = 0, t_pin = 0, t_clk = 0, t_dq = 0, t_wr = 0, t_up = 0, worst_ref = 0;
reg        ready = 0, up = 0;
reg  [2:0] v = 0;                          // read words on their way: CL3
reg [15:0] p0 = 0, p1 = 0, p2 = 0;
reg [17:0] b_ad = 0;
reg  [1:0] b_n = 0;
reg  [1:0] dqm1 = 0, dqm2 = 0;

initial begin
	dq_o = 0; dq_o_oe = 0;
	for (i = 0; i < 4; i = i + 1) begin t_act[i] = 0; t_rdy[i] = 0; row_[i] = 0; end
end

task bad(input [8*40:1] s); begin
	if (STRICT != 0) begin
		errors = errors + 1;
		if (errors <= 12) $display("CHIP %m %0s at %0t ps", s, $time);
	end
end endtask

always @(cs_n, ras_n, cas_n, we_n, ba, a, dqm) begin
	t_pin = $time;
	if (cs_n === 1'b0 && t_clk > 0 && $time - t_clk < TIH) bad("hold");
end
integer wh = 0;
always @(dq_i, dq_i_oe) begin
	t_dq = $time;
	if (STRICT != 0 && t_wr > 0 && $time - t_wr < 1000) begin
		errors = errors + 1; wh = wh + 1; if (wh <= 3) $display("CHIP %m hold, write data at %0t ps", $time);
	end
end

integer rel = 0;                                // the pads let go of a word before its hold time is over
always @(negedge dq_i_oe) if (STRICT != 0 && t_wr > 0 && $time - t_wr < 1000) begin rel = rel + 1; if (rel <= 3) $display("CHIP released at %0t ps", $time); end

wire [17:0] ad = {ba, row_[ba][5:0], a[9:0]};
wire        cmd = cs_n === 1'b0 && !(ras_n && cas_n && we_n);
always @(posedge clk) begin : chip
	time pre;
	if (t_clk > 0 && $time - t_clk < 6000) bad("tCK at CL3");
	t_clk = $time;
	v <= {v[1:0], b_n != 0}; p1 <= p0; p2 <= p1;
	if (b_n != 0) begin p0 <= mem[b_ad]; b_ad <= {b_ad[17:2], b_ad[1:0] + 2'd1}; b_n <= b_n - 2'd1; end
	dqm1 <= dqm; dqm2 <= dqm1;
	if (dq_o_oe && dq_i_oe) bad("the two drive DQ at once");
	if (ready && t_ref > 0 && $time - t_ref > worst_ref) worst_ref = $time - t_ref;
	if (cmd) begin
	if ($time - t_pin < TIS) bad("setup");
	if (!up) begin up = 1; t_up = $time; if ($time < 200000000) bad("a command in the first 200 us"); end
	case ({ras_n, cas_n, we_n})
	3'b011: begin
		if (!ready) bad("ACTIVE before start-up ended");
		if (open_[ba]) bad("ACTIVE to an open bank");
		if ($time < t_rdy[ba]) bad("ACTIVE with the auto precharge pending (tRP, tDAL)");
		if (t_act[ba] > 0 && $time < t_act[ba] + TRC) bad("tRC");
		if (t_any > 0 && $time < t_any + TRRD) bad("tRRD");
		if (t_ref > 0 && $time < t_ref + TRFC) bad("tRFC before ACTIVE");
		if ($time < t_mrd + 2 * TCK) bad("tMRD");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time; t_any = $time;
	end
	3'b101, 3'b100: begin
		if (!open_[ba]) bad("READ or WRITE to a closed bank");
		if ($time < t_act[ba] + TRCD) bad("tRCD");
		if (!a[10]) bad("no auto precharge");
		if (we_n) begin
			reads = reads + 1; p0 <= mem[ad]; v[0] <= 1; b_ad <= {ad[17:2], ad[1:0] + 2'd1}; b_n <= 2'd3;
			if (b_n != 0) bad("a READ inside a burst");
			pre = $time + 4 * TCK;
			if (pre < t_act[ba] + TRAS) bad("tRAS at the auto precharge");
			t_rdy[ba] = pre + TRP;
		end else begin
			writes = writes + 1; t_wr = $time;
			if (b_n != 0 || v != 0) bad("a WRITE inside a read");
			if (!dq_i_oe) bad("WRITE data not driven");
			if ($time - t_dq < TIS) bad("setup, write data");
			if (!dqm[0]) mem[ad][7:0]  = dq_i[7:0];
			if (!dqm[1]) mem[ad][15:8] = dq_i[15:8];
			pre = $time + TWR;
			if (pre < t_act[ba] + TRAS) bad("tRAS at the auto precharge");
			t_rdy[ba] = pre + TRP;
			if (t_rdy[ba] < $time + TDAL) t_rdy[ba] = $time + TDAL;
		end
		open_[ba] = 0;
	end
	3'b010: begin
		if (!a[10]) bad("PRECHARGE of one bank");
		open_ = 0; for (i = 0; i < 4; i = i + 1) t_rdy[i] = $time + TRP;
	end
	3'b001: begin
		refreshes = refreshes + 1; if (!ready) init_ref = init_ref + 1;
		if (open_ != 0) bad("REFRESH, a bank open");
		for (i = 0; i < 4; i = i + 1) if ($time < t_rdy[i]) bad("REFRESH, the precharge pending");
		if (t_ref > 0 && $time < t_ref + TRFC) bad("tRFC, REFRESH to REFRESH");
		if (ready && $time - t_ref > TREFI) bad("refresh later than 7.8 us");
		t_ref = $time;
	end
	3'b000: begin
		if (a != 13'h232 || ba != 0) bad("mode: CL3, burst 4, single writes");
		if (init_ref < NREF) bad("mode register before the refreshes");
		if ($time < t_ref + TRFC) bad("tRFC before the mode register");
		ready = 1; t_mrd = $time;
	end
	default: bad("a command this core does not use");
	endcase
	end
end

// CL3: the word is there tAC after the second clock that follows the READ, and stays tOH past the next one
always @(posedge clk) begin
	if (v[1]) begin
		dq_o <= #(TOH + DI) ~dq_o;
		dq_o <= #(TAC + DI) (dqm2 != 0) ? ~p1 : p1;
		dq_o_oe <= #(TAC + DI) 1'b1;
	end else begin
		dq_o <= #(TOH + DI) ~dq_o;
		dq_o_oe <= #(TOH + DI) 1'b0;
	end
end
endmodule
