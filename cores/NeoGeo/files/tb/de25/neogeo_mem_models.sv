// SPDX-License-Identifier: GPL-3.0-or-later
// Memory models for the Neo Geo benches, in whole clocks of 96 MHz: neogeo_chip, a strict IS42VM16320G (rules in
// clocks at 96.67 MHz: tRCD 2, tRP 2, tRAS 5, tRC 6, tRFC 8, tWR 2, tRRD 2), and neogeo_ddr, an Avalon DDR port.

module neogeo_chip #(parameter integer CHIP = 0, parameter integer STRICT = 1)
(
	input             clk,
	input             cs_n, ras_n, cas_n, we_n,
	input       [1:0] ba,
	input      [12:0] a,
	input       [1:0] dqm,
	input      [15:0] d,
	output reg [15:0] q,
	output reg        oe
);
reg  [15:0] mem [0:(1<<25)-1];       // {ba, row, col}
integer e_rcd = 0, e_rp = 0, e_ras = 0, e_rc = 0, e_rfc = 0, e_rrd = 0, e_wr = 0, e_bank = 0, e_ref = 0, e_mode = 0;
integer n_act = 0, n_ref = 0, n_rd = 0, n_wr = 0;
integer t = 1000, t_ref = 0, t_la = 0;
integer t_act [0:3];
integer t_pre [0:3];                 // when the bank began to precharge
integer t_wr  [0:3];
integer ap_at [0:3];
reg  [3:0] open = 0, ap = 0;
reg [12:0] row [0:3];
reg [15:0] pq [0:7];
reg  [7:0] pv = 0;
reg        mode_ok = 0;
integer    b, k;
initial for (b = 0; b < 4; b = b + 1) begin t_act[b] = 0; t_pre[b] = 0; t_wr[b] = 0; ap_at[b] = 0; end
wire integer errs = e_rcd + e_rp + e_ras + e_rc + e_rfc + e_rrd + e_wr + e_bank + e_ref + e_mode;

always @(posedge clk) begin
	t = t + 1;
	for (b = 0; b < 4; b = b + 1) if (ap[b] && t >= ap_at[b]) begin ap[b] = 0; open[b] = 0; t_pre[b] = ap_at[b]; end
	q  <= pv[0] ? pq[0] : 16'hDEAD;
	oe <= pv[0];
	for (k = 0; k < 7; k = k + 1) pq[k] = pq[k + 1];
	pv = pv >> 1;
	case ({cs_n, ras_n, cas_n, we_n})
		4'b0011: begin
			n_act = n_act + 1;
			if (!mode_ok) e_mode = e_mode + 1;
			if (open[ba]) e_bank = e_bank + 1;
			if (t - t_pre[ba] < 2) e_rp = e_rp + 1;
			if (t - t_act[ba] < 6) e_rc = e_rc + 1;
			if (t - t_la < 2) e_rrd = e_rrd + 1;
			if (t - t_ref < 8) e_rfc = e_rfc + 1;
			open[ba] = 1; row[ba] = a; t_act[ba] = t; t_la = t;
		end
		4'b0101: begin
			n_rd = n_rd + 1;
			if (!open[ba] || ap[ba]) e_bank = e_bank + 1;
			if (t - t_act[ba] < 2) e_rcd = e_rcd + 1;
			for (k = 0; k < 4; k = k + 1) begin
				pq[k] = mem[{ba, row[ba], a[9:2], a[1:0] + k[1:0]}];
				pv[k] = 1;
			end
			if (a[10]) begin ap[ba] = 1; ap_at[ba] = t + 4; if (ap_at[ba] - t_act[ba] < 5) e_ras = e_ras + 1; end
		end
		4'b0100: begin
			n_wr = n_wr + 1;
			if (!open[ba] || ap[ba]) e_bank = e_bank + 1;
			if (t - t_act[ba] < 2) e_rcd = e_rcd + 1;
			if (!dqm[0]) mem[{ba, row[ba], a[9:0]}][7:0]  = d[7:0];
			if (!dqm[1]) mem[{ba, row[ba], a[9:0]}][15:8] = d[15:8];
			t_wr[ba] = t;
			pv = 0;
			if (a[10]) begin ap[ba] = 1; ap_at[ba] = t + 2; if (ap_at[ba] - t_act[ba] < 5) e_ras = e_ras + 1; end
		end
		4'b0010: begin
			for (b = 0; b < 4; b = b + 1) if ((a[10] || ba == b[1:0]) && open[b]) begin
				if (t - t_act[b] < 5) e_ras = e_ras + 1;
				if (t - t_wr[b] < 2) e_wr = e_wr + 1;
				open[b] = 0; ap[b] = 0; t_pre[b] = t;
			end
			pv = 0;                        // the burst ends CL - 1 clocks after the command
		end
		4'b0001: begin
			n_ref = n_ref + 1;
			for (b = 0; b < 4; b = b + 1) if (open[b] || t - t_pre[b] < 2) e_ref = e_ref + 1;
			if (t - t_ref < 8) e_rfc = e_rfc + 1;
			t_ref = t;
		end
		4'b0000: begin
			if (|open || t - t_ref < 8) e_mode = e_mode + 1;
			mode_ok = (a[9:0] == 10'h222);
		end
		default: ;
	endcase
end
endmodule

module neogeo_ddr #(parameter integer MB = 256)
(
	input             clk,
	input      [31:0] latency,       // clocks from an accepted read to its first word
	input             hiccup,        // the port is at times busy for no reason
	input             DDRAM_CLK,
	output            DDRAM_BUSY,
	input       [7:0] DDRAM_BURSTCNT,
	input      [28:0] DDRAM_ADDR,    // 0x30000000 >> 3 and up
	output reg [63:0] DDRAM_DOUT,
	output reg        DDRAM_DOUT_READY,
	input             DDRAM_RD,
	input      [63:0] DDRAM_DIN,
	input       [7:0] DDRAM_BE,
	input             DDRAM_WE
);
localparam integer AW = $clog2(MB) + 17;
reg [63:0] mem [0:(1<<AW)-1];
reg [28:0] qa [0:7];
reg  [7:0] qn [0:7];
integer    qt [0:7];
integer    now = 0, k, bad = 0;
reg  [2:0] h = 0, tl = 0;
reg  [7:0] got = 0;
assign DDRAM_BUSY = ((tl + 3'd1) == h) | (hiccup & &now[6:4] & now[0]);
initial DDRAM_DOUT_READY = 0;
always @(posedge clk) begin
	now <= now + 1;
	DDRAM_DOUT_READY <= 0;
	DDRAM_DOUT <= {4{16'hDEAD}};
	if (DDRAM_RD & ~DDRAM_BUSY) begin
		qa[tl] <= DDRAM_ADDR; qn[tl] <= DDRAM_BURSTCNT; qt[tl] <= now + latency; tl <= tl + 1'd1;
		if (DDRAM_ADDR[28:25] != 4'b0011) bad = bad + 1;
	end
	if (DDRAM_WE & ~DDRAM_BUSY) for (k = 0; k < 8; k = k + 1) if (DDRAM_BE[k]) mem[DDRAM_ADDR[AW-1:0]][k*8 +: 8] <= DDRAM_DIN[k*8 +: 8];
	if (h != tl && now >= qt[h]) begin
		DDRAM_DOUT_READY <= 1;
		DDRAM_DOUT <= mem[qa[h][AW-1:0] + {21'd0, got}];
		got <= got + 1'd1;
		if (got + 8'd1 == qn[h]) begin got <= 0; h <= h + 1'd1; end
	end
end
endmodule
