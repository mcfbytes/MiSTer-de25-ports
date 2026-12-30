// SPDX-License-Identifier: GPL-3.0-or-later
// One IS42VM16320G-6 (x16, 4 banks) for this port's benches: CL2, burst 4 both ways, rows left open, and the data sheet's limits.
// A read word is turned over outside its valid time. A word never written reads as a hash of its address; the two banks of
// a mirror pair (BA0) hash alike, as the loader fills them.
`timescale 1ps/1ps
module toaplan_sdram_model #(
	parameter integer STRICT = 1, DI = 0, CHIP = 0, INIT_US = 200,
	parameter integer TAC = 8000, TOH = 1800, TIS = 1500, TIH = 1000, NREF = 8, TCK2 = 10000,
	parameter integer TRCD = 18000, TRP = 18000, TRAS = 42000, TRC = 60000, TRFC = 80000, TRRD = 12000, TWR = 15000,
	parameter integer TREFI = 7812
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
int unsigned errors = 0, reads = 0, writes = 0, refreshes = 0, init_ref = 0, acts = 0;
logic [15:0] mem [int unsigned];
function automatic logic [15:0] fill(input logic [25:0] w);
	logic [31:0] h; h = {6'd0, w & ~26'h0800000} * 32'h9E3779B1; h ^= h >> 15; h *= 32'h85EBCA77; h ^= h >> 13; return h[15:0];
endfunction
function automatic logic [15:0] cell_(input logic [25:0] w); return mem.exists(int'(w)) ? mem[int'(w)] : fill(w); endfunction
reg  [3:0] open_ = 0;
reg [12:0] row_ [0:3];
longint    t_act [0:3], t_pre [0:3], t_wrec [0:3], t_any = -1000000000, t_ref = -1000000000, t_mrd = -1000000000, t_pin = 0, t_clk = 0, t_dq = 0, t_wr = -1000000000;
longint    worst_ref = 0, first_ref = 0;
reg        ready = 0, up = 0;
reg [25:0] rad = 0, wad = 0; reg [2:0] rn = 0, wn = 0;     // words left of a read, of a write
reg        v0 = 0; reg [15:0] p0 = 0;      // the word for the next clock
reg  [1:0] dqm1 = 0;
int        wh = 0, rel = 0;
longint    n_clk = 0, n_rd = -100; reg [1:0] b_rd = 0;     // clock number and bank of the last READ

initial begin
	dq_o = 0; dq_o_oe = 0;
	for (int i = 0; i < 4; i++) begin t_act[i] = -1000000000; t_pre[i] = -1000000000; t_wrec[i] = -1000000000; row_[i] = 0; end
end
wire on = STRICT != 0;
function automatic longint now(); return longint'($time); endfunction
task automatic bad(input string s);
	if (on) begin errors++; if (errors <= 12) $display("CHIP%0d %s at %0t ps", CHIP, s, $time); end
endtask

always @(cs_n, ras_n, cas_n, we_n, ba, a, dqm) begin
	t_pin = now();
	if (t_clk > 0 && now() - t_clk < TIH && up) bad("hold");
end
always @(dq_i) begin
	t_dq = now();
	if (on && now() - t_wr < TIH) begin errors++; wh++; if (wh <= 3) $display("CHIP%0d hold, write data at %0t ps", CHIP, $time); end
end
always @(negedge dq_i_oe) if (on && now() - t_wr < TIH) begin errors++; rel++; if (rel <= 3) $display("CHIP%0d released at %0t ps", CHIP, $time); end

wire cmd = cs_n === 1'b0 && !(ras_n && cas_n && we_n);
wire [25:0] ad = {1'(CHIP), ba, row_[ba], a[9:0]};
always @(posedge clk) begin : chip
	longint t; logic wbeat; logic [25:0] wa; logic [15:0] w;
	t = now();
	if (t_clk > 0 && up && t - t_clk < TCK2) bad("tCK at CL2");
	t_clk = t; n_clk++;
	// CL2: a word is taken at READ + 2, so the chip puts it out at READ + 1; DQM, two clocks as well, is that of the last clock
	dq_o <= #(TOH + DI) ~dq_o;
	if (v0) begin
		dq_o <= #(TAC + DI) (dqm1 != 0) ? ~p0 : p0;
		dq_o_oe <= #(TAC + DI) 1'b1;
	end else dq_o_oe <= #(TOH + DI) 1'b0;
	dqm1 = dqm;
	v0 = 0;
	if (rn != 0) begin v0 = 1; p0 = cell_(rad); rad[1:0] = rad[1:0] + 2'd1; rn = rn - 3'd1; end
	wbeat = 0; wa = wad;
	if (wn != 0) begin wbeat = 1; wa = wad; wad[1:0] = wad[1:0] + 2'd1; wn = wn - 3'd1; end
	if (dq_o_oe && dq_i_oe) bad("the two drive DQ at once");
	if (dqm != a[12:11] && cmd && {ras_n, cas_n, we_n} != 3'b011 && {ras_n, cas_n, we_n} != 3'b000) bad("DQM and A[12:11] differ");
	if (cmd) begin
		if (t - t_pin < TIS) bad("setup");
		if (!up) begin up = 1; if (t < INIT_US * 1000000) bad("a command in the first 200 us"); end
		case ({ras_n, cas_n, we_n})
		3'b011: begin
			acts++;
			if (!ready) bad("ACTIVE before start-up ended");
			if (open_[ba]) bad("ACTIVE to an open bank");
			if (t < t_pre[ba] + TRP) bad("tRP");
			if (t < t_act[ba] + TRC) bad("tRC");
			if (t < t_any + TRRD) bad("tRRD");
			if (t < t_ref + TRFC) bad("tRFC before ACTIVE");
			if (t < t_mrd + 2 * TCK2) bad("tMRD");
			open_[ba] = 1; row_[ba] = a; t_act[ba] = t; t_any = t;
		end
		3'b101, 3'b100: begin
			if (!open_[ba]) bad("READ or WRITE to a closed bank");
			if (t < t_act[ba] + TRCD) bad("tRCD");
			if (a[10]) bad("an auto precharge");
			if (rn != 0) bad("a command inside a read's burst");
			if (wn != 0) bad("a command inside a write's burst");
			if (we_n) begin reads++; n_rd = n_clk; b_rd = ba; v0 = 1; p0 = cell_(ad); rad = {ad[25:2], ad[1:0] + 2'd1}; rn = 3'd3; end
			else begin
				if (v0) bad("a WRITE with read words on their way");
				writes++; wbeat = 1; wa = ad; wad = {ad[25:2], ad[1:0] + 2'd1}; wn = 3'd3;
			end
		end
		3'b010: begin
			for (int i = 0; i < 4; i++) if (a[10] || ba == 2'(i)) begin
				if (open_[i]) begin
					if (t < t_act[i] + TRAS) bad("tRAS");
					if (t < t_wrec[i] + TWR) bad("tWR");
					t_pre[i] = t;
				end
				if (!ready) t_pre[i] = t;
				open_[i] = 0;
			end
			// at CL2 a PRECHARGE of the bank that is read cuts the burst two clocks later: the first free clock is READ + 4
			if ((a[10] || ba == b_rd) && n_clk - n_rd < 4) bad("a PRECHARGE that cuts a read's burst");
		end
		3'b001: begin
			refreshes++; if (!ready) init_ref++;
			if (open_ != 0) bad("REFRESH, a bank open");
			for (int i = 0; i < 4; i++) if (t < t_pre[i] + TRP) bad("REFRESH, the precharge pending");
			if (t < t_ref + TRFC) bad("tRFC, REFRESH to REFRESH");
			if (ready) begin if (first_ref == 0) first_ref = t; if (t - t_ref > worst_ref) worst_ref = t - t_ref; end
			t_ref = t;
		end
		3'b000: begin
			if (a != 13'h022 || ba != 0) bad("mode: CL2, burst 4 both ways");
			if (init_ref < NREF) bad("mode register before the refreshes");
			if (t < t_ref + TRFC) bad("tRFC before the mode register");
			ready = 1; t_mrd = t;
		end
		default: bad("a command this core does not use");
		endcase
	end
	if (wbeat && dqm != 2'b11) begin
		if (!dq_i_oe) bad("WRITE data not driven");
		if (t - t_dq < TIS) bad("setup, write data");
		w = cell_(wa); if (!dqm[0]) w[7:0] = dq_i[7:0]; if (!dqm[1]) w[15:8] = dq_i[15:8];
		mem[int'(wa)] = w;
		t_wr = t; t_wrec[wa[24:23]] = t;
	end
end
// the refreshes after start-up against 8192 in 64 ms, by their mean distance
function automatic int mean_ref(); return int'((t_ref - first_ref) / 1000 / longint'(refreshes - init_ref > 1 ? refreshes - init_ref - 1 : 1)); endfunction
endmodule
