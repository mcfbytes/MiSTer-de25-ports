// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM (4 banks, 8192 rows, x16, burst length 1, CL2 or CL3) for tb/de25/md_sdram.sh: read data
// only inside its valid window, and checks of the power-up sequence, tCK tRCD tRP tRAS tRC tDPL tRFC tRRD tMRD, commands
// to closed or precharging banks, setup and hold at the pins, and the refresh rate over any 64 ms / 8192 x 32 rows.
`timescale 1ps/1ps
module md_sdram_model #(
	parameter integer CL = 3, parameter NAME = "",
	parameter integer T_AC = 5500, T_OH = 2500, T_IS = 1500, T_IH = 1000, T_CK = (CL == 2) ? 10000 : 6000,
	parameter integer T_RCD = 18000, T_RP = 18000, T_RAS = 42000, T_RC = 60000, T_WR = 15000, T_RFC = 80000,
	parameter integer T_RRD = 12000, T_PWR = 200000000, STRICT_INIT = 1, REF_AVG = 7812500
)
(
	input        clk,
	input        cs_n, ras_n, cas_n, we_n,
	input  [1:0] ba,
	input [12:0] a,
	input  [1:0] dqm,
	inout [15:0] dq
);
integer errors = 0, refreshes = 0, reads = 0, writes = 0, cmds = 0, initref = 0, edges = 0;
reg [15:0] mem [0:(1<<22)-1];   // {ba, row, col} folded: col 8:7 is 0 in the bench's addresses
reg        open_ [0:3], ap_pend [0:3];
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], ap_at [0:3], t_wr [0:3];
time       t_last_act = 0, t_rfc = 0, t_mrd = 0, t_pin = 0, t_dq = 0, t_clk = 0, tck = 0, t_first = 0;
time       ref_t [0:31];
reg        mode_set = 0, pre_all = 0, gapcheck = 1;
integer    nref = 0;

task automatic err(input string s); begin
	errors = errors + 1;
	if (errors <= 8) $display("%sCHIP %s at %0t ps", NAME, s, $time);
end endtask
function [21:0] fold(input [1:0] b, input [12:0] r, input [8:0] c); fold = {b, r[10:0], c} ^ {13'd0, r[12:11], 7'd0}; endfunction

integer i;
initial begin
	for (i = 0; i < 4; i = i + 1) begin open_[i] = 0; ap_pend[i] = 0; t_act[i] = 0; t_pre[i] = 0; t_wr[i] = 0; end
	for (i = 0; i < 32; i = i + 1) ref_t[i] = 0;
end

always @(cs_n, ras_n, cas_n, we_n, ba, a, dqm) begin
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
reg [3:0]  rv = 0;              // rv[k]: a word whose tAC starts k edges from now
reg [15:0] rd [0:3];
reg [1:0]  dqm_d = 0;
reg  [3:0] cmd;
integer b;
always @(posedge clk) begin
	tck = $time - t_clk; t_clk = $time; edges = edges + 1;
	if (edges == 1) t_first = $time;
	if (edges > 2 && tck + 20 < T_CK) err($sformatf("tCK %0t ps at CL%0d", tck, CL));
	cmd = {cs_n, ras_n, cas_n, we_n};
	if (edges > 2 && $time - t_pin < T_IS) err($sformatf("command setup %0t ps", $time - t_pin));
	for (b = 0; b < 4; b = b + 1) if (ap_pend[b] && $time >= ap_at[b]) begin ap_pend[b] = 0; open_[b] = 0; t_pre[b] = ap_at[b]; end
	wr_edge = 0;
	rv = rv >> 1; rd[0] = rd[1]; rd[1] = rd[2]; rd[2] = rd[3];
	if (edges > 2 && !cs_n && cmd[2:0] != 3'b111) cmds = cmds + 1;
	if (edges > 2) case (cmd)
	4'b0011: begin
		if (!mode_set) err("ACTIVE before MODE REGISTER SET");
		if (open_[ba]) err("ACTIVE to an open or precharging bank");
		if ($time - t_pre[ba] < T_RP) err($sformatf("tRP %0t ps", $time - t_pre[ba]));
		if (t_act[ba] > 0 && $time - t_act[ba] < T_RC) err($sformatf("tRC %0t ps", $time - t_act[ba]));
		if (t_last_act > 0 && $time - t_last_act < T_RRD) err("tRRD");
		if ($time < t_rfc) err($sformatf("ACTIVE inside tRFC, %0t ps early", t_rfc - $time));
		if ($time < t_mrd) err("tMRD");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time; t_last_act = $time;
	end
	4'b0101, 4'b0100: begin
		if (!open_[ba] || ap_pend[ba]) err("READ or WRITE to a closed or precharging bank");
		if ($time - t_act[ba] < T_RCD) err($sformatf("tRCD %0t ps", $time - t_act[ba]));
		if (we_n) begin
			reads = reads + 1; rv[CL-1] = 1; rd[CL-1] = mem[fold(ba, row_[ba], a[8:0])];
			if (en) err("READ on a driven bus");
		end else begin
			writes = writes + 1; wr_edge = 1; t_wr[ba] = $time;
			if ($time - t_dq < T_IS) err($sformatf("write data setup %0t ps", $time - t_dq));
			if (^dq === 1'bx) err("write data not driven");
			if (rv[2:0] != 0) err("WRITE before the read data has left the bus");
			if (!dqm[0]) mem[fold(ba, row_[ba], a[8:0])][7:0] = dq[7:0];
			if (!dqm[1]) mem[fold(ba, row_[ba], a[8:0])][15:8] = dq[15:8];
		end
		if (a[10]) begin
			ap_pend[ba] = 1;
			ap_at[ba] = $time + (we_n ? tck : (T_WR > tck ? 2 * tck : tck));
			if (ap_at[ba] < t_act[ba] + T_RAS) err($sformatf("auto precharge inside tRAS, %0t ps after ACTIVE", ap_at[ba] - t_act[ba]));
		end
	end
	4'b0010: begin
		if (STRICT_INIT && $time - t_first < T_PWR) err("PRECHARGE inside the power-up wait");
		for (b = 0; b < 4; b = b + 1) if (a[10] || ba == b) begin
			if (open_[b] && $time - t_act[b] < T_RAS) err($sformatf("tRAS %0t ps", $time - t_act[b]));
			if (open_[b] && $time - t_wr[b] < T_WR) err($sformatf("tDPL %0t ps", $time - t_wr[b]));
			if (open_[b] || a[10]) t_pre[b] = $time;
			open_[b] = 0; ap_pend[b] = 0;
		end
		if (a[10]) pre_all = 1;
	end
	4'b0001: begin
		for (b = 0; b < 4; b = b + 1) begin
			if (open_[b]) err("REFRESH with a bank open");
			if ($time - t_pre[b] < T_RP) err("tRP to REFRESH");
		end
		if ($time < t_rfc) err("REFRESH inside tRFC");
		if (STRICT_INIT && !pre_all) err("REFRESH before PRECHARGE ALL");
		if (!mode_set) initref = initref + 1;
		else begin
			// any 33 refreshes in a row span 32 average intervals at most
			if (gapcheck && nref >= 32 && $time - ref_t[nref % 32] > 32 * REF_AVG) err($sformatf("32 refreshes took %0t ps", $time - ref_t[nref % 32]));
			ref_t[nref % 32] = $time; nref = nref + 1;
		end
		t_rfc = $time + T_RFC; refreshes = refreshes + 1;
	end
	4'b0000: begin
		if (STRICT_INIT && (!pre_all || initref < 2)) err("MODE REGISTER SET without PRECHARGE ALL and 2 REFRESH");
		if ($time < t_rfc) err("MODE REGISTER SET inside tRFC");
		for (b = 0; b < 4; b = b + 1) if (open_[b]) err("MODE REGISTER SET with a bank open");
		if (ba != 0) err("MODE REGISTER SET with BA not 0");
		if (a != {6'b000100, CL[2:0], 4'b0000}) err($sformatf("mode register %h: not CL%0d, BL1, single writes", a, CL));
		mode_set = 1; t_mrd = $time + 2 * tck;
	end
	default: ;
	endcase
	// the word is on the pins from tAC after edge CL-1 to tOH after edge CL, X around it; DQM two clocks ahead masks it
	if (rv[0]) begin en <= #(T_OH) 1'b1; drv <= #(T_OH) 16'hxxxx; drv <= #(T_AC) {dqm_d[1] ? 8'hzz : rd[0][15:8], dqm_d[0] ? 8'hzz : rd[0][7:0]}; end
	else en <= #(T_OH) 1'b0;
	dqm_d = dqm;
end
endmodule
