// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM (4 banks, 8192 rows, 10-bit columns, x16) at CAS latency 3, burst 2, for
// tb/de25/coco3_sdram.sh: data only inside its valid window, and checks of the power-up sequence, tRCD tRP tRAS tRC tWR
// tRFC tRRD tMRD, commands to a precharging bank, setup and hold at the pins, and the gap between refreshes.
`timescale 1ps/1ps
module coco3_sdram_model #(
	parameter integer T_AC = 5500, T_OH = 2500, T_IS = 1500, T_IH = 1000,
	parameter integer T_RCD = 18000, T_RP = 18000, T_RAS = 42000, T_RC = 60000, T_WR = 15000, T_RFC = 80000,
	parameter integer T_RRD = 12000, T_PWR = 200000000, REF_GAP = 7812500
)
(
	input        clk,
	input        cs_n, ras_n, cas_n, we_n,
	input  [1:0] ba,
	input [12:0] a,
	input  [1:0] dqm,
	inout [15:0] dq
);
integer errors = 0, refreshes = 0, reads = 0, writes = 0, initref = 0, edges = 0;
reg [15:0] mem [0:(1<<22)-1];   // bank 0 alone, {row, col[8:0]}: the core holds A9 at 0 in a column command
reg        open_ [0:3], ap_pend [0:3];
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], ap_at [0:3];
time       t_last_act = 0, t_rfc = 0, t_mrd = 0, t_pin = 0, t_dq = 0, t_clk = 0, tck = 0, t_first = 0, t_ref = 0, worst = 0;
reg        mode_set = 0, pre_all = 0, counted = 0;

task automatic err(input string s); begin
	errors = errors + 1;
	if (errors <= 8) $display("CHIP %s at %0t ps", s, $time);
end endtask

// what a word holds until it is written
function [15:0] fill(input [21:0] w); fill = w[15:0] ^ {w[21:16], w[9:0]} ^ 16'h5aa5; endfunction
integer i;
initial begin
	for (i = 0; i < 4; i = i + 1) begin open_[i] = 0; ap_pend[i] = 0; t_act[i] = 0; t_pre[i] = 0; ap_at[i] = 0; row_[i] = 0; end
	for (i = 0; i < (1 << 22); i = i + 1) mem[i] = fill(i[21:0]);
end

always @(cs_n, ras_n, cas_n, we_n, ba, a) begin
	t_pin = $time;
	if (edges > 2 && $time - t_clk < T_IH) err($sformatf("command hold %0t ps", $time - t_clk));
end
reg wr_edge = 0;
always @(dq) begin
	t_dq = $time;
	if (wr_edge && $time - t_clk < T_IH) err($sformatf("write data hold %0t ps", $time - t_clk));
end

// q[0] is the word on the pins from this edge's tAC to the next edge's tOH
reg [15:0] q_d [0:3]; reg q_v [0:3];
initial for (i = 0; i < 4; i = i + 1) q_v[i] = 0;
reg [15:0] drv; reg en = 0;
assign dq = en ? drv : 16'hzzzz;
reg  [3:0] cmd;
reg [21:0] w;
integer b, k;
always @(posedge clk) begin
	tck = $time - t_clk; t_clk = $time; edges = edges + 1;
	if (edges == 1) t_first = $time;
	cmd = {cs_n, ras_n, cas_n, we_n};
	if (edges > 2 && $time - t_pin < T_IS) err($sformatf("command setup %0t ps", $time - t_pin));
	for (b = 0; b < 4; b = b + 1) if (ap_pend[b] && $time >= ap_at[b]) begin ap_pend[b] = 0; open_[b] = 0; t_pre[b] = ap_at[b]; end
	wr_edge = 0;
	for (k = 0; k < 3; k = k + 1) begin q_v[k] = q_v[k+1]; q_d[k] = q_d[k+1]; end
	q_v[3] = 0;
	if (edges > 2) case (cmd)
	4'b0011: begin
		if (!mode_set) err("ACTIVE before MODE REGISTER SET");
		if (open_[ba]) err("ACTIVE to an open or precharging bank");
		if (t_pre[ba] > 0 && $time - t_pre[ba] < T_RP) err("tRP");
		if (t_act[ba] > 0 && $time - t_act[ba] < T_RC) err($sformatf("tRC %0t ps", $time - t_act[ba]));
		if (t_last_act > 0 && $time - t_last_act < T_RRD) err("tRRD");
		if ($time < t_rfc) err("tRFC to ACTIVE");
		if ($time < t_mrd) err("tMRD");
		if (ba != 0) err("a bank the bench does not use");
		open_[ba] = 1; ap_pend[ba] = 0; row_[ba] = a; t_act[ba] = $time; t_last_act = $time;
	end
	4'b0101, 4'b0100: begin
		if (a[9]) err("column address bit 9 is set");
		if (!open_[ba] || ap_pend[ba]) err("READ or WRITE to a closed or precharging bank");
		if ($time - t_act[ba] < T_RCD) err($sformatf("tRCD %0t ps", $time - t_act[ba]));
		w = {row_[ba], a[8:0]};
		if (we_n) begin
			reads = reads + 1;
			if (dqm != 0) err("READ with a byte masked");
			q_v[2] = 1; q_d[2] = mem[w]; q_v[3] = 1; q_d[3] = mem[{w[21:1], ~w[0]}];
		end else begin
			writes = writes + 1; wr_edge = 1;
			if (en || q_v[0]) err("WRITE into a read's data");
			if ($time - t_dq < T_IS) err($sformatf("write data setup %0t ps", $time - t_dq));
			if (^dq === 1'bx) err("write data not driven");
			if (dqm != 2'b01 && dqm != 2'b10) err("WRITE not of one byte");
			if (!dqm[0]) mem[w][7:0] = dq[7:0];
			if (!dqm[1]) mem[w][15:8] = dq[15:8];
		end
		if (a[10]) begin
			ap_pend[ba] = 1;
			ap_at[ba] = $time + (we_n ? 2 * tck : ((T_WR + tck - 1) / tck) * tck);
			if (ap_at[ba] < t_act[ba] + T_RAS) begin err("tRAS on an auto precharge"); ap_at[ba] = t_act[ba] + T_RAS; end
		end else err("no auto precharge");
	end
	4'b0010: begin
		if ($time - t_first < T_PWR) err("PRECHARGE inside the power-up wait");
		for (b = 0; b < 4; b = b + 1) if (a[10] || ba == b) begin open_[b] = 0; t_pre[b] = $time; end
		if (a[10]) pre_all = 1;
	end
	4'b0001: begin
		for (b = 0; b < 4; b = b + 1) begin
			if (open_[b]) err("REFRESH with a bank open");
			if (t_pre[b] > 0 && $time - t_pre[b] < T_RP) err("tRP to REFRESH");
		end
		if ($time < t_rfc) err("REFRESH inside tRFC");
		if (!pre_all) err("REFRESH before PRECHARGE ALL");
		// from the first refresh after the start-up on: before it nothing is stored yet (REF_GAP is checked there too)
		if (counted && $time - t_ref > worst) worst = $time - t_ref;
		counted = mode_set;
		if (!mode_set) initref = initref + 1;
		t_rfc = $time + T_RFC; t_ref = $time; refreshes = refreshes + 1;
	end
	4'b0000: begin
		if (!pre_all || initref < 8) err("MODE REGISTER SET without PRECHARGE ALL and 8 REFRESH");
		if ($time < t_rfc) err("MODE REGISTER SET inside tRFC");
		if (ba != 0) err("MODE REGISTER SET with BA not 0");
		if (a != 13'h231) err("mode register not CL3, BL2, single writes");
		mode_set = 1; t_mrd = $time + 2 * tck; t_ref = $time;
	end
	default: ;
	endcase
	if (mode_set && $time - t_ref > REF_GAP) begin err("no refresh for too long"); t_ref = $time; end
	if (q_v[0]) begin en <= #(T_OH) 1'b1; drv <= #(T_OH) 16'hxxxx; drv <= #(T_AC) q_d[0]; end
	else en <= #(T_OH) 1'b0;
end
endmodule
