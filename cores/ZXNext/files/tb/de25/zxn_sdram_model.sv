// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM for tb/de25/zxn_sdram_tb.sv, after the QL and Amstrad ports': x16, burst of 2, single writes, CAS
// latency CL. Data only inside its valid window, and checks of the power-up sequence, tRCD tRP tRAS tRC tWR tRFC tRRD tMRD,
// commands to a precharging bank, setup and hold of the pins, and the gap between refreshes. STRICT=0 checks nothing, for the
// DE10's text. `mem` is in the core's word addresses: NEW=1 has the DE25's row and column, NEW=0 the DE10's.
`timescale 1ps/1ps
module zxn_sdram_model #(
	parameter integer CL = 3, NEW = 1, STRICT = 1, T_AC = 5500, T_OH = 2500, T_IS = 1500, T_IH = 1000,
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
reg [15:0] mem [0:(1<<20)-1];
reg        open_ [0:3], ap_pend [0:3];
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], ap_at [0:3];
time       t_last_act = 0, t_rfc = 0, t_mrd = 0, t_pin = 0, t_dq = 0, t_clk = 0, tck = 0, t_first = 0, t_ref = 0, worst = 0;
reg        mode_set = 0, pre_all = 0;
reg        gapcheck = 1;

task automatic err(input string s); begin
	if (STRICT) errors = errors + 1;
	if (STRICT && errors <= 8) $display("CHIP %s at %0t ps", s, $time);
end endtask
function [19:0] fold(input [12:0] r, input [9:0] c); fold = NEW ? {c[8:1], r[10:0], c[0]} : {r[10:0], c[8:0]}; endfunction

integer i;
initial for (i = 0; i < 4; i = i + 1) begin open_[i] = 0; ap_pend[i] = 0; t_act[i] = 0; t_pre[i] = 0; end

always @(cs_n, ras_n, cas_n, we_n, ba, a) begin
	t_pin = $time;
	if (edges > 0 && $time - t_clk < T_IH) err($sformatf("command hold %0t ps", $time - t_clk));
end
reg wr_edge = 0;
always @(dq) begin
	t_dq = $time;
	if (wr_edge && $time - t_clk < T_IH) err($sformatf("write data hold %0t ps", $time - t_clk));
end

reg [15:0] drv; reg en = 0;
assign dq = en ? drv : 16'hzzzz;
reg  [4:0] rp = 0;                 // rp[k], dp[k]: a word whose drive starts k edges from now
reg [15:0] dp [0:4];
reg  [3:0] cmd;
integer b;
always @(posedge clk) begin
	tck = $time - t_clk; t_clk = $time; edges = edges + 1;
	if (edges == 1) t_first = $time;
	cmd = {cs_n, ras_n, cas_n, we_n};
	if ($time - t_pin < T_IS) err($sformatf("command setup %0t ps", $time - t_pin));
	for (b = 0; b < 4; b = b + 1) if (ap_pend[b] && $time >= ap_at[b]) begin ap_pend[b] = 0; open_[b] = 0; t_pre[b] = ap_at[b]; end
	wr_edge = 0;
	rp = rp >> 1; for (b = 0; b < 4; b = b + 1) dp[b] = dp[b+1];
	if (^cmd === 1'bx) err("unknown command");
	case (cmd)   // from the first edge on: the pins' power-up level counts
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
		if (a[9] || row_[ba][12:11] != 0 || ba != 0) err("address outside the core's range");
		if (!open_[ba] || ap_pend[ba]) err("READ or WRITE to a closed or precharging bank");
		if ($time - t_act[ba] < T_RCD) err($sformatf("tRCD %0t ps", $time - t_act[ba]));
		if (we_n) begin
			reads = reads + 1; rp[CL-1] = 1; rp[CL] = 1;
			if (dqm != 0) err("READ with a byte masked");
			dp[CL-1] = mem[fold(row_[ba], a[9:0])]; dp[CL] = mem[fold(row_[ba], a[9:0] ^ 10'd1)];
		end else begin
			writes = writes + 1; wr_edge = 1;
			if (en || rp != 0) err("WRITE on a bus the chip drives");
			if ($time - t_dq < T_IS) err($sformatf("write data setup %0t ps", $time - t_dq));
			if (^dq === 1'bx) err("write data not driven");
			if (dqm == 2'b11) err("WRITE with both bytes masked");
			if (!dqm[0]) mem[fold(row_[ba], a[9:0])][7:0] = dq[7:0];
			if (!dqm[1]) mem[fold(row_[ba], a[9:0])][15:8] = dq[15:8];
		end
		if (a[10]) begin
			ap_pend[ba] = 1;
			ap_at[ba] = $time + (we_n ? 2 * tck : T_WR);   // a write: tWR, then tRP; the sheet's tDAL is 30 ns
			if (ap_at[ba] < t_act[ba] + T_RAS) ap_at[ba] = t_act[ba] + T_RAS;
		end else err("READ or WRITE without auto precharge");
	end
	4'b0010: begin
		if (STRICT_INIT && $time - t_first < T_PWR) err("PRECHARGE inside the power-up wait");
		for (b = 0; b < 4; b = b + 1) if (a[10] || ba == b) begin open_[b] = 0; t_pre[b] = $time; end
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
		if (a != (13'h201 | CL << 4)) err("mode register not CL, BL2, single writes");
		mode_set = 1; t_mrd = $time + 2 * tck; t_ref = $time;
	end
	default: ;
	endcase
	if (mode_set && gapcheck && $time - t_ref > REF_GAP) begin err("no refresh for too long"); t_ref = $time; end
	// a READ at edge n: its word is on the pins from edge n+CL-1 plus tAC to edge n+CL plus tOH, X around it
	if (rp[0]) begin en <= #(T_OH) 1'b1; drv <= #(T_OH) 16'hxxxx; drv <= #(T_AC) dp[0]; end
	else en <= #(T_OH) 1'b0;
end
endmodule
