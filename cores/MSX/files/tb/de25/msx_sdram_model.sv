// SPDX-License-Identifier: GPL-3.0-or-later
// One IS42VM16320G-shaped chip (4 banks, 8192 rows, 1024 columns, x16, CL2, burst length 1) for msx_sdram_tb.sv, in two
// states for Verilator: read data is right only inside its valid window and inverted next to it. It checks the start-up order,
// tRCD tRP tRAS tRC tDPL tRFC tRRD tMRD, set-up and hold of every command and write, and the gap between refreshes.
// Figures and the NO_TRAS_LOCKOUT switch are those of the SNES port's model; that one has no start-up checks and is not two-state.
`timescale 1ps/1ps
module msx_sdram_model #(
	parameter int T_AC = 8000, T_OH = 2500, T_HZ = 8000, T_IS = 1500, T_IH = 1000, T_RCD = 18000, T_RP = 18000, T_RAS = 42000, T_RC = 60000,
	parameter int T_WR = 15000, T_RFC = 80000, T_RRD = 12000, T_PWR = 200000000, REF_GAP = 7812500, NAME = 0,
	parameter int NO_TRAS_LOCKOUT = 0         // 1: auto precharge starts after the access, whatever tRAS says
)
(
	input  logic        clk, cs_n, ras_n, cas_n, we_n,
	input  logic  [1:0] ba,
	input  logic [12:0] a,
	input  logic  [1:0] dqm,
	input  logic [15:0] di,
	output logic [15:0] dout,
	output logic        oe
);
int errors = 0, refreshes = 0, reads = 0, writes = 0, edges = 0, initref = 0;
int n_ap = 0, n_tras_dep = 0;            // accesses, and those whose auto precharge meets tRAS only by the chip's lockout
logic [15:0] mem [logic [24:0]];         // {ba, row, col}
bit        is_open [4], ap_pend [4];
bit [12:0] row [4];
longint    t_act [4], t_pre [4], ap_at [4];
longint    t_last_act = -1000000, t_rfc = 0, t_mrd = 0, t_pin = 0, t_dq = 0, t_clk = 0, tck = 11640, t_first = 0, t_ref = 0, worst = 0;
bit        mode_set = 0, pre_all = 0, wr_edge = 0, r1 = 0, r2 = 0;
bit [15:0] d1, d2;

function automatic void err(string s);
	errors++;
	if (errors <= 6) $display("CHIP%0d %s at %0t ps", NAME, s, $time);
endfunction

initial begin
	oe = 0; dout = 16'h5AA5;
	for (int i = 0; i < 4; i++) begin t_act[i] = -1000000; t_pre[i] = -1000000; end
end
always @(cs_n, ras_n, cas_n, we_n, ba, a) begin
	t_pin = $time;
	if (edges > 2 && $time - t_clk < T_IH) err($sformatf("command hold %0d ps", $time - t_clk));
end
always @(di) begin
	t_dq = $time;
	if (wr_edge && $time - t_clk < T_IH) err($sformatf("write data hold %0d ps", $time - t_clk));
end

always @(posedge clk) begin
	automatic logic [24:0] ad;
	tck = $time - t_clk; t_clk = $time; edges++;
	if (edges == 1) t_first = $time;
	if (edges > 2 && $time - t_pin < T_IS) err($sformatf("command setup %0d ps", $time - t_pin));
	for (int b = 0; b < 4; b++) if (ap_pend[b] && $time >= ap_at[b]) begin ap_pend[b] = 0; is_open[b] = 0; t_pre[b] = ap_at[b]; end
	wr_edge = 0;
	r2 = r1; d2 = d1; r1 = 0;
	ad = {ba, row[ba], a[9:0]};
	if (edges > 2 && !cs_n) case ({ras_n, cas_n, we_n})
	3'b011: begin
		if (!mode_set) err("ACTIVE before the mode register");
		if (is_open[ba]) err("ACTIVE to an open or precharging bank");
		if ($time - t_pre[ba] < T_RP) err("tRP");
		if ($time - t_act[ba] < T_RC) err($sformatf("tRC %0d ps", $time - t_act[ba]));
		if ($time - t_last_act < T_RRD) err("tRRD");
		if ($time < t_rfc) err("tRFC to ACTIVE");
		if ($time < t_mrd) err("tMRD");
		is_open[ba] = 1; row[ba] = a; t_act[ba] = $time; t_last_act = $time;
	end
	3'b101, 3'b100: begin
		if (!is_open[ba] || ap_pend[ba]) err("READ or WRITE to a closed or precharging bank");
		if ($time - t_act[ba] < T_RCD) err($sformatf("tRCD %0d ps", $time - t_act[ba]));
		if (we_n) begin
			reads++; r1 = 1; d1 = mem.exists(ad) ? mem[ad] : 16'hDEAD;
			if (dqm != 0) err("READ with a masked byte");
		end else begin
			writes++; wr_edge = 1;
			if ($time - t_dq < T_IS) err($sformatf("write data setup %0d ps", $time - t_dq));
			if (dqm == 2'b11 || dqm == 2'b00) err("WRITE is not of one byte");
			if (!mem.exists(ad)) mem[ad] = 16'hDEAD;
			if (!dqm[0]) mem[ad][7:0]  = di[7:0];
			if (!dqm[1]) mem[ad][15:8] = di[15:8];
		end
		if (a[10]) begin
			ap_pend[ba] = 1;
			ap_at[ba] = $time + (we_n ? tck : (T_WR > tck ? 2 * tck : tck));
			n_ap++;
			if ($time + (we_n ? tck : T_WR) < t_act[ba] + T_RAS) n_tras_dep++;
			if (NO_TRAS_LOCKOUT == 0 && ap_at[ba] < t_act[ba] + T_RAS) ap_at[ba] = t_act[ba] + T_RAS;
		end else err("no auto precharge");
	end
	3'b010: begin
		if ($time - t_first < T_PWR) err("PRECHARGE inside the power-up wait");
		for (int b = 0; b < 4; b++) if (a[10] || ba == b[1:0]) begin is_open[b] = 0; t_pre[b] = $time; end
		if (a[10]) pre_all = 1;
	end
	3'b001: begin
		for (int b = 0; b < 4; b++) begin
			if (is_open[b]) err("REFRESH with a bank open");
			if ($time - t_pre[b] < T_RP) err("tRP to REFRESH");
		end
		if ($time < t_rfc) err("REFRESH inside tRFC");
		if (!pre_all) err("REFRESH before PRECHARGE ALL");
		if (mode_set && $time - t_ref > worst) worst = $time - t_ref;
		if (!mode_set) initref++;
		t_rfc = $time + T_RFC; t_ref = $time; refreshes++;
	end
	3'b000: begin
		if (!pre_all || initref < 8) err("mode register before PRECHARGE ALL and 8 REFRESH");
		if ($time < t_rfc) err("mode register inside tRFC");
		if (ba != 0 || a != 13'h220) err("mode register is not CL2, burst 1, single writes");
		mode_set = 1; t_mrd = $time + 2 * tck; t_ref = $time;
	end
	default: ;
	endcase
	if (mode_set && $time - t_ref > REF_GAP) begin err("no refresh for too long"); t_ref = $time; end
	// CL2: r2 is set on the edge after the READ; the word is right from tAC after it to tOH after the next one
	if (r2) begin oe <= #(T_OH) 1'b1; dout <= #(T_OH) ~d2; dout <= #(T_AC) d2; end
	else begin oe <= #(T_HZ) 1'b0; dout <= #(T_OH) ~dout; end
end
endmodule
