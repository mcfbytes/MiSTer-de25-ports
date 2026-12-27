// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM (4 banks, x16, CAS latency 3, bursts of 8 on reads, single writes) for archie_sdram_tb.sv:
// read data only inside its valid window, and checks of the start-up, tRCD tRP tRAS tRC tWR tRFC tMRD, commands to an open
// or precharging bank, DQM, setup and hold of the pins, two drivers on the bus, and the gap between refreshes.
`timescale 1ps/1ps
module archie_sdram_model #(
	parameter integer T_AC = 5500, T_OH = 2500, T_IS = 1500, T_IH = 800,
	parameter integer T_RCD = 18000, T_RP = 18000, T_RAS = 42000, T_RC = 60000, T_WR = 15000, T_RFC = 80000,
	parameter integer T_PWR = 200000000, STRICT_INIT = 1, REF_GAP = 7900000
)
(
	input        clk,
	input        ras_n, cas_n, we_n,
	input  [1:0] ba,
	input [12:0] a,
	input  [1:0] dqm,
	inout [15:0] dq
);
integer errors = 0, reads = 0, writes = 0, refreshes = 0, initref = 0, edges = 0;
reg [15:0] mem [0:(1<<23)-1];             // {ba, row[11:0], col[8:0]}: the core's 16 MB
reg        open_ [0:3], ap_pend [0:3];
reg [12:0] row_ [0:3];
time       t_act [0:3], t_pre [0:3], ap_at [0:3];
time       t_rfc = 0, t_mrd = 0, t_pin = 0, t_dq = 0, t_clk = 0, tck = 0, t_first = 0, t_ref = 0, worst = 0;
reg        mode_set = 0, pre_all = 0, wr_edge = 0;

task automatic err(input string s); begin
	errors = errors + 1;
	if (errors <= 8) $display("CHIP %m %s at %0t ps", s, $time);
end endtask
function [22:0] fold(input [1:0] b, input [12:0] r, input [9:0] c); fold = {b, r[11:0], c[8:0]}; endfunction
function [15:0] pat(input [22:0] i); pat = i[15:0] * 16'd40503 ^ {i[22:16], 9'h1a5}; endfunction

integer i, b;
initial begin
	for (i = 0; i < 4; i = i + 1) begin open_[i] = 0; ap_pend[i] = 0; t_act[i] = 0; t_pre[i] = 0; ap_at[i] = 0; row_[i] = 0; end
	for (i = 0; i < (1 << 23); i = i + 1) mem[i] = pat(i);
end
always @(ras_n, cas_n, we_n, ba, a, dqm) begin
	t_pin = $time;
	if (edges > 0 && $time - t_clk < T_IH) err($sformatf("command hold %0t ps", $time - t_clk));
end
always @(dq) begin
	t_dq = $time;
	if (wr_edge && $time - t_clk < T_IH) err($sformatf("write data hold %0t ps", $time - t_clk));
end

// the read burst: rk counts edges from the READ; word k leaves the chip after edge 2+k and stands at edge 3+k
reg [15:0] drv; reg en = 0;
assign dq = en ? drv : 16'hzzzz;
reg        rb = 0;
integer    rk = 0;
reg  [1:0] rba; reg [12:0] rrow; reg [9:0] rcol;
reg  [2:0] rw;

always @(posedge clk) begin
	tck = $time - t_clk; t_clk = $time; edges = edges + 1;
	if (edges == 1) t_first = $time;
	if ($time - t_pin < T_IS) err($sformatf("command setup %0t ps", $time - t_pin));
	for (b = 0; b < 4; b = b + 1) if (ap_pend[b] && $time >= ap_at[b]) begin ap_pend[b] = 0; open_[b] = 0; t_pre[b] = ap_at[b]; end
	wr_edge = 0;
	if (^{ras_n, cas_n, we_n} === 1'bx) err("unknown command");
	if (rb && rk >= 1 && rk <= 8 && dqm !== 2'b00) err("a byte of the read burst is masked");
	case ({ras_n, cas_n, we_n})           // from the first edge on: the pins' power-up level counts
	3'b011: begin
		if (!mode_set) err("ACTIVE before MODE REGISTER SET");
		if (open_[ba]) err("ACTIVE to an open or precharging bank");
		if ($time - t_pre[ba] < T_RP) err("tRP");
		if (t_act[ba] > 0 && $time - t_act[ba] < T_RC) err("tRC");
		if ($time < t_rfc) err("tRFC to ACTIVE");
		if ($time < t_mrd) err("tMRD");
		if (a[12]) err("a row beyond the core's 16 MB");
		open_[ba] = 1; row_[ba] = a; t_act[ba] = $time;
	end
	3'b101, 3'b100: begin
		if (!open_[ba] || ap_pend[ba]) err("READ or WRITE to a closed or precharging bank");
		if ($time - t_act[ba] < T_RCD) err($sformatf("tRCD %0t ps", $time - t_act[ba]));
		if (rb) err("READ or WRITE inside a read burst");
		if (a[9]) err("a column beyond the core's 16 MB");
		if (we_n) begin
			reads = reads + 1; rb = 1; rk = 0; rba = ba; rrow = row_[ba]; rcol = a[9:0];
			if (!a[10]) err("READ without auto precharge");
		end else begin
			writes = writes + 1; wr_edge = 1;
			if (en) err("WRITE on a driven bus");
			if ($time - t_dq < T_IS) err($sformatf("write data setup %0t ps", $time - t_dq));
			if (^dq === 1'bx) err("write data not driven");
			if (!dqm[0]) mem[fold(ba, row_[ba], a[9:0])][7:0] = dq[7:0];
			if (!dqm[1]) mem[fold(ba, row_[ba], a[9:0])][15:8] = dq[15:8];
		end
		if (a[10]) begin
			ap_pend[ba] = 1;
			ap_at[ba] = $time + (we_n ? 8 * tck : (T_WR > tck ? 2 * tck : tck));
			if (ap_at[ba] < t_act[ba] + T_RAS) ap_at[ba] = t_act[ba] + T_RAS;
		end
	end
	3'b010: begin
		if (STRICT_INIT && $time - t_first < T_PWR) err("PRECHARGE inside the power-up wait");
		for (b = 0; b < 4; b = b + 1) if (a[10] || ba == b) begin
			if (open_[b] && $time - t_act[b] < T_RAS) err("tRAS");
			if (ap_pend[b]) err("PRECHARGE to a bank that precharges itself");
			open_[b] = 0; t_pre[b] = $time;
		end
		if (a[10]) pre_all = 1;
	end
	3'b001: begin
		for (b = 0; b < 4; b = b + 1) begin
			if (open_[b]) err("REFRESH with a bank open");
			if ($time - t_pre[b] < T_RP) err("tRP to REFRESH");
		end
		if ($time < t_rfc) err("REFRESH inside tRFC");
		if (STRICT_INIT && !pre_all) err("REFRESH before PRECHARGE ALL");
		if (mode_set && $time - t_ref > worst) worst = $time - t_ref;
		if (!mode_set) initref = initref + 1;
		t_rfc = $time + T_RFC; t_ref = $time; refreshes = refreshes + 1;
	end
	3'b000: begin
		if (STRICT_INIT && (!pre_all || initref < 8)) err("MODE REGISTER SET without PRECHARGE ALL and 8 REFRESH");
		if ($time < t_rfc) err("MODE REGISTER SET inside tRFC");
		if (ba != 0) err("MODE REGISTER SET with BA not 0");
		if (a != 13'h233) err("mode register not CL3, BL8, single writes");
		mode_set = 1; t_mrd = $time + 2 * tck; t_ref = $time;
	end
	default: ;
	endcase
	if (mode_set && $time - t_ref > REF_GAP) begin err("no refresh for too long"); t_ref = $time; end
	if (rb) begin
		if (rk >= 2 && rk < 10) begin
			rw = rcol[2:0] + rk - 2;
			en <= #(T_OH) 1'b1; drv <= #(T_OH) 16'hxxxx; drv <= #(T_AC) mem[fold(rba, rrow, {rcol[9:3], rw})];
		end
		if (rk == 10) begin en <= #(T_OH) 1'b0; rb = 0; end
		rk = rk + 1;
	end
end
endmodule
