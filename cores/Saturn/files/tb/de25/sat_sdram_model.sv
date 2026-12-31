// SPDX-License-Identifier: GPL-3.0-or-later
// One IS42VM16320G (4 banks, 8192 rows, 1024 columns, x16) for the Saturn core's benches, or with other limits one chip
// of the SDRAM module (sat_ddr_tb.sv): every command rule in time,
// not in clocks, the bus as the chip drives it, and DQM on reads two clocks later. nCS picks the chip (CHIP).
`timescale 1ps/1ps
module sat_sdram_model #(
	parameter integer CHIP = 0, BL = 2, RB = 6, CB = 10, MW = 2 + RB + CB,     // row and column bits in use; memory
	parameter integer T_AC = 5500, T_OH = 2500, T_LZ = 1000, RT = 0,       // RT: the board's and the I/O cells' round trip
	parameter integer T_IS = 1500, T_IH = 800, T_CK = 6000,
	parameter integer T_RCD = 18000, T_RP = 18000, T_RAS = 42000, T_RC = 60000, T_WR = 15000, T_RFC = 80000, T_RRD = 12000,
	parameter integer WR_CK = 1               // 1: a WRITE's own precharge starts at a whole clock after tWR; 0: after tWR's time (tDAL = tWR + tRP)
)
(
	input             clk, cs, ras_n, cas_n, we_n,
	input       [1:0] ba,
	input      [12:0] a,
	input       [1:0] dqm,
	input      [15:0] d,
	output reg [15:0] q,
	output reg        q_en        // the chip drives the bus (tLZ to tHZ)
);
integer errors = 0, refs = 0, mrs = 0, acts = 0, used = 0;
reg [15:0] mem [0:(1<<MW)-1];     // {ba, row, col}: the rows the core may use
reg [12:0] row_ [0:3]; reg open_ [0:3], ap [0:3];
time t_act [0:3], t_pre [0:3], t_wr [0:3], ap_at [0:3], last_row [0:255], t_last_act = 0, t_rfc = 0, t_mrd = 0, t_pin = 0, t_clk = 0, tck = 0, t_first = 0;
reg mode_set = 0; integer cl = 3, bl = 1, i, b, k;
task err(input [8*40-1:0] s); begin errors = errors + 1; if (errors <= 10) $display("FAIL chip %0d: %0s at %0t ps", CHIP, s, $time); end endtask
initial begin
	q_en = 0; q = 16'hxxxx;
	for (i = 0; i < 4; i = i + 1) begin open_[i] = 0; ap[i] = 0; t_act[i] = 0; t_pre[i] = 0; t_wr[i] = 0; end
	for (i = 0; i < 256; i = i + 1) last_row[i] = 0;
end
always @(cs, ras_n, cas_n, we_n, ba, a, dqm) begin
	t_pin = $time;
	if (t_clk > 0 && $time - t_clk < T_IH) err("command hold");
end
reg [15:0] rq [0:7]; reg rv [0:7]; reg [1:0] m1 = 0, m2 = 0;
initial for (i = 0; i < 8; i = i + 1) rv[i] = 0;
wire sel = (cs == CHIP[0]);
always @(posedge clk) begin
	if (t_clk > 0) begin tck = $time - t_clk; if (tck < T_CK) err("clock period"); end else t_first = $time;
	t_clk = $time;
	if ($time > 20000 && $time - t_pin < T_IS) err("command setup");
	for (b = 0; b < 4; b = b + 1) if (ap[b] && $time >= ap_at[b]) begin ap[b] = 0; open_[b] = 0; t_pre[b] = ap_at[b]; end
	for (k = 0; k < 7; k = k + 1) begin rq[k] = rq[k+1]; rv[k] = rv[k+1]; end rv[7] = 0;
	if (sel && {ras_n, cas_n, we_n} != 3'b111) used = used + 1;
	if (sel) case ({ras_n, cas_n, we_n})
	3'b011: begin
		acts = acts + 1;
		if (open_[ba]) err("ACTIVE to an open bank");
		if ($time - t_pre[ba] < T_RP) err("tRP");
		if (t_act[ba] > 0 && $time - t_act[ba] < T_RC) err("tRC");
		if (t_last_act > 0 && $time - t_last_act < T_RRD) err("tRRD");
		if ($time < t_rfc) err("ACTIVE inside tRFC");
		if ($time < t_mrd || !mode_set) err("ACTIVE before the mode is set");
		if ((a >> RB) != 0) err("a row outside the core's map");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time; t_last_act = $time; last_row[{ba, a[5:0]}] = $time;
	end
	3'b101, 3'b100: begin
		if (!open_[ba] || ap[ba]) err("READ or WRITE to a closed bank");
		if ($time - t_act[ba] < T_RCD) err("tRCD");
		if ((a[9:0] >> CB) != 0) err("a column outside the core's map");
		if (!we_n) begin
			if (^d === 1'bx) err("write data not driven");
			if (!dqm[0]) mem[{ba, row_[ba][RB-1:0], a[CB-1:0]}][7:0]  = d[7:0];
			if (!dqm[1]) mem[{ba, row_[ba][RB-1:0], a[CB-1:0]}][15:8] = d[15:8];
			t_wr[ba] = $time;
			if (a[10]) begin ap[ba] = 1; ap_at[ba] = $time + (WR_CK ? ((T_WR + tck - 1) / tck) * tck : T_WR); end
		end else begin
			for (k = 0; k < bl; k = k + 1) begin rv[cl-1+k] = 1; rq[cl-1+k] = mem[{ba, row_[ba][RB-1:0], a[CB-1:1], a[0] ^ k[0]}]; end
			if (a[10]) begin ap[ba] = 1; ap_at[ba] = $time + bl * tck; end
		end
		if (a[10] && ap_at[ba] - t_act[ba] < T_RAS) err("tRAS");
	end
	3'b010: for (b = 0; b < 4; b = b + 1) if (a[10] || ba == b) begin
		if (open_[b] && ($time - t_wr[b] < T_WR || $time - t_act[b] < T_RAS)) err("tWR or tRAS before PRECHARGE");
		open_[b] = 0; ap[b] = 0; t_pre[b] = $time;
	end
	3'b001: begin
		for (b = 0; b < 4; b = b + 1) if (open_[b] || $time - t_pre[b] < T_RP) err("REFRESH with a bank not closed");
		if ($time < t_rfc) err("REFRESH inside tRFC");
		t_rfc = $time + T_RFC; refs = refs + 1;
	end
	3'b000: begin
		for (b = 0; b < 4; b = b + 1) if (open_[b]) err("MODE with a bank open");
		if ($time < t_rfc) err("MODE inside tRFC");
		if (!mode_set && (refs < 8 || $time - t_first < 200000000)) err("the power-up sequence is short");
		cl = a[6:4]; bl = 1 << a[2:0]; mode_set = 1; mrs = mrs + 1; t_mrd = $time + 2 * tck;
		if (cl != 3 || bl != BL || !a[9]) err("mode register");
	end
	default: ;
	endcase
end
// the word for the clock edge to come: from tAC after this edge until tOH after the next one
reg v0; reg [15:0] w0; reg [1:0] mk;
always @(posedge clk) begin
	#1 v0 = rv[0]; w0 = rq[0]; mk = m2; m2 = m1; m1 = dqm;
	q <= #(T_OH + RT) 16'hxxxx;
	if (v0) begin q_en <= #(T_LZ) 1'b1; q <= #(T_AC + RT) {mk[1] ? 8'hxx : w0[15:8], mk[0] ? 8'hxx : w0[7:0]}; end
	else q_en <= #(T_OH + RT) 1'b0;
end
endmodule
