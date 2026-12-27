// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM (4 banks, 8192 rows, 10-bit columns, x16, burst length 1) for the Enterprise bench (the
// SAM-Coupe port's model, with checks for an explicit PRECHARGE):
// data only inside its valid window, and checks of the power-up sequence, tRCD tRP tRAS tRC tDPL tRFC tRRD tMRD,
// commands to a precharging bank, commands at the pins' power-up level, setup and hold of command and data pins, and the gap between refreshes.
`timescale 1ps/1ps
module ep_sdram_model #(
	parameter integer T_AC = 8000, T_OH = 2500, T_IS = 1500, T_IH = 1000,
	parameter integer T_RCD = 18000, T_RP = 18000, T_RAS = 42000, T_RC = 60000, T_WR = 15000, T_RFC = 80000,
	parameter integer T_RRD = 12000, T_PWR = 200000000, STRICT_INIT = 1, REF_GAP = 15600000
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
reg [15:0] mem [0:(1<<24)-1];   // {ba, row, col[8:0]}: the controller holds A9 at 0 in a column command
reg        open_ [0:3], ap_pend [0:3];
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], ap_at [0:3], t_wr [0:3];
time       t_last_act = 0, t_rfc = 0, t_mrd = 0, t_pin = 0, t_dq = 0, t_clk = 0, tck = 0, t_first = 0, t_ref = 0, worst = 0;
reg        mode_set = 0, pre_all = 0;
reg        gapcheck = 1;

task automatic err(input string s); begin
	errors = errors + 1;
	if (errors <= 8) $display("CHIP %s at %0t ps", s, $time);
end endtask
function [23:0] fold(input [1:0] b, input [12:0] r, input [9:0] c); fold = {b, r, c[8:0]}; endfunction

integer i;
initial for (i = 0; i < 4; i = i + 1) begin open_[i] = 0; ap_pend[i] = 0; t_act[i] = 0; t_pre[i] = 0; t_wr[i] = 0; end

always @(cs_n, ras_n, cas_n, we_n, ba, a) begin
	t_pin = $time;
	if (edges > 2 && $time - t_clk < T_IH) err($sformatf("command hold %0t ps", $time - t_clk));
end
reg wr_edge = 0;
always @(dq) begin
	t_dq = $time;
	if (wr_edge && $time - t_clk < T_IH) err($sformatf("write data hold %0t ps", $time - t_clk));
end

reg [15:0] drv; reg en = 0;
assign dq = en ? drv : 16'hzzzz;
reg        r1 = 0, r2 = 0;
reg [15:0] d1, d2;
reg  [3:0] cmd;
integer b;
always @(posedge clk) begin
	tck = $time - t_clk; t_clk = $time; edges = edges + 1;
	if (edges == 1) t_first = $time;
	cmd = {cs_n, ras_n, cas_n, we_n};
	if (edges > 2 && $time - t_pin < T_IS) err($sformatf("command setup %0t ps", $time - t_pin));
	for (b = 0; b < 4; b = b + 1) if (ap_pend[b] && $time >= ap_at[b]) begin ap_pend[b] = 0; open_[b] = 0; t_pre[b] = ap_at[b]; end
	wr_edge = 0;
	r2 = r1; d2 = d1; r1 = 0;
	case (cmd)
	4'b0011: begin
		if (!mode_set) err("ACTIVE before MODE REGISTER SET");
		if (open_[ba]) err("ACTIVE to an open or precharging bank");
		if ($time - t_pre[ba] < T_RP) err("tRP");
		if (t_act[ba] > 0 && $time - t_act[ba] < T_RC) err("tRC");
		if (t_last_act > 0 && $time - t_last_act < T_RRD) err("tRRD");
		if ($time < t_rfc) err("tRFC to ACTIVE");
		if ($time < t_mrd) err("tMRD");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time; t_last_act = $time;
	end
	4'b0101, 4'b0100: begin
		if (a[9]) err("column address bit 9 is set");
		if (!open_[ba] || ap_pend[ba]) err("READ or WRITE to a closed or precharging bank");
		if ($time - t_act[ba] < T_RCD) err($sformatf("tRCD %0t ps", $time - t_act[ba]));
		if (we_n) begin
			reads = reads + 1; r1 = 1; d1 = mem[fold(ba, row_[ba], a[9:0])];
			if (en) err("READ on a driven bus");
		end else begin
			writes = writes + 1; wr_edge = 1; t_wr[ba] = $time;
			if ($time - t_dq < T_IS) err($sformatf("write data setup %0t ps", $time - t_dq));
			if (^dq === 1'bx) err("write data not driven");
			if (dqm == 2'b11) err("WRITE with both bytes masked");
			if (!dqm[0]) mem[fold(ba, row_[ba], a[9:0])][7:0] = dq[7:0];
			if (!dqm[1]) mem[fold(ba, row_[ba], a[9:0])][15:8] = dq[15:8];
		end
		if (a[10]) begin
			ap_pend[ba] = 1;
			ap_at[ba] = $time + (we_n ? tck : (T_WR > tck ? 2 * tck : tck));
			if (ap_at[ba] < t_act[ba] + T_RAS) ap_at[ba] = t_act[ba] + T_RAS;
		end
	end
	4'b0010: begin
		if (STRICT_INIT && $time - t_first < T_PWR) err("PRECHARGE inside the power-up wait");
		for (b = 0; b < 4; b = b + 1) if (a[10] || ba == b) begin
			if (open_[b] && $time - t_act[b] < T_RAS) err("tRAS to PRECHARGE");
			if (open_[b] && t_wr[b] > t_act[b] && $time - t_wr[b] < T_WR) err("tWR to PRECHARGE");
			if (open_[b]) t_pre[b] = $time;
			open_[b] = 0; ap_pend[b] = 0;
		end
		if (!mode_set) for (b = 0; b < 4; b = b + 1) t_pre[b] = $time;
		if (a[10]) pre_all = 1;
	end
	4'b0001: begin
		for (b = 0; b < 4; b = b + 1) begin
			if (open_[b]) err("REFRESH with a bank open");
			if ($time - t_pre[b] < T_RP) err("tRP to REFRESH");
		end
		if ($time < t_rfc) err("REFRESH inside tRFC");
		if (STRICT_INIT && !pre_all) err("REFRESH before PRECHARGE ALL");
		if (mode_set && gapcheck && $time - t_ref > worst) worst = $time - t_ref;
		if (!mode_set) initref = initref + 1;
		t_rfc = $time + T_RFC; t_ref = $time; refreshes = refreshes + 1;
	end
	4'b0000: begin
		if (STRICT_INIT && (!pre_all || initref < 8)) err("MODE REGISTER SET without PRECHARGE ALL and 8 REFRESH");
		if ($time < t_rfc) err("MODE REGISTER SET inside tRFC");
		if (ba != 0) err("MODE REGISTER SET with BA not 0");
		if (a != 13'h220) err("mode register not CL2, BL1, single writes");
		mode_set = 1; t_mrd = $time + 2 * tck; t_ref = $time;
	end
	default: ;
	endcase
	if (mode_set && gapcheck && $time - t_ref > REF_GAP) begin err("no refresh for too long"); t_ref = $time; end
	// CL2: the word is on the pins from the next edge's tAC before... edge n+1 + tAC to edge n+2 + tOH, X around it
	if (r2) begin en <= #(T_OH) 1'b1; drv <= #(T_OH) 16'hxxxx; drv <= #(T_AC) d2; end
	else en <= #(T_OH) 1'b0;
end
endmodule
