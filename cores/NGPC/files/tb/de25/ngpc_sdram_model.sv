// SPDX-License-Identifier: GPL-3.0-or-later
// An IS42VM16320G-shaped SDRAM (x16, 4 banks, 13-bit rows, 10-bit columns) for tb/de25/ngpc_sdram.sh: CL2, BL1, auto
// precharge, and checks of tRCD tRP tRAS tRC tRFC tRRD tWR tMRD, start-up, refresh spacing, command setup and hold.
`timescale 1ps/1ps
module ngpc_sdram_model #(
	parameter integer STRICT = 1,          // 0: data only, for the DE10 text, whose board has another chip
	parameter integer TCK = 10172, TAC = 8000, TOH = 2500, TIS = 1500, TIH = 1000,
	parameter integer TRCD = 18000, TRP = 18000, TRAS = 48000, TRC = 66000, TRFC = 80000, TRRD = 15000, TWR = 15000,
	parameter integer XRET = 5000          // the way from the PLL to the clock pin and of DQ back to the I/O register
)
(
	input  wire        clk, cke, cs_n, ras_n, cas_n, we_n,
	input  wire  [1:0] ba,
	input  wire [12:0] a,
	input  wire  [1:0] dqm,
	input  wire [15:0] dq_i,
	input  wire        dq_i_oe,
	output reg  [15:0] dq_o,
	output reg         dq_o_oe
);
integer errors = 0, reads = 0, writes = 0, refreshes = 0, worst_ref = 0;
// only the 4 MB the core uses: bank 0, rows 0 to 2047
reg [15:0] mem [0:(1<<21)-1];
reg        open_ [0:3];
reg [12:0] row_ [0:3];
integer    b;
time       t_act [0:3], t_pre [0:3], t_ref = 0, t_mrd = 0, t_pin = 0, t_clk = 0, t_any = 0, t_dq = 0, t_wr = 0;
reg        ready = 0;
integer    init_ref = 0;
reg        r_v = 0;
reg [15:0] r_d = 0;

initial begin
	dq_o = 0; dq_o_oe = 0;
	for (b = 0; b < 4; b = b + 1) begin open_[b] = 0; t_act[b] = 0; t_pre[b] = 0; row_[b] = 0; end
end

task bad(input [8*40:1] s); begin
	if (STRICT != 0) begin
		errors = errors + 1;
		if (errors <= 12) $display("FAIL %m: %0s at %0t ps", s, $time);
	end
end endtask

always @(cs_n, ras_n, cas_n, we_n, ba, a, dqm) begin
	t_pin = $time;
	if (t_clk > 0 && $time - t_clk < TIH && cke) bad("hold");
end
// DQ also carries this chip's own read data, so it is held to setup and hold at a WRITE only
always @(dq_i, dq_i_oe) begin
	t_dq = $time;
	if (t_wr > 0 && $time - t_wr < TIH) bad("hold, write data");
end

wire [20:0] ad = {row_[ba][10:0], a[9:0]};
always @(posedge clk) begin
	t_clk = $time;
	r_v <= 0;
	if (cke) begin
		if ($time - t_pin < TIS) bad("setup");
		if (^{cs_n, ras_n, cas_n, we_n} === 1'bx) bad("X on the command pins");
		if (ready && t_ref > 0 && $time - t_ref > worst_ref) worst_ref = $time - t_ref;
		case ({cs_n, ras_n, cas_n, we_n})
		4'b0011: begin
			if (!ready) bad("ACTIVE before start-up ended");
			if (open_[ba]) bad("ACTIVE to an open bank");
			if ($time < t_pre[ba] + TRP) bad("tRP");
			if ($time < t_act[ba] + TRC) bad("tRC");
			if ($time < t_any + TRRD) bad("tRRD");
			if ($time < t_ref + TRFC) bad("tRFC before ACTIVE");
			if ($time < t_mrd + 15000) bad("tMRD");
			if (ba != 0 || a > 13'd2047) bad("outside the 4 MB window");
			open_[ba] = 1; row_[ba] = a; t_act[ba] = $time; t_any = $time;
		end
		4'b0101, 4'b0100: begin
			if (!open_[ba]) bad("READ or WRITE to a closed bank");
			if ($time < t_act[ba] + TRCD) bad("tRCD");
			if (!a[10]) bad("no auto precharge");
			if (we_n) begin
				reads = reads + 1; r_v <= 1; r_d <= mem[ad];
				if (dq_i_oe) bad("the controller drives DQ at a READ");
				t_pre[ba] = $time + TCK;         // BL1: the precharge starts one clock after the READ
			end else begin
				writes = writes + 1;
				if (!dq_i_oe || ^dq_i === 1'bx) bad("WRITE data not driven");
				if ($time - t_dq < TIS) bad("setup, write data");
				t_wr = $time;
				if (!dqm[0]) mem[ad][7:0]  = dq_i[7:0];
				if (!dqm[1]) mem[ad][15:8] = dq_i[15:8];
				t_pre[ba] = $time + ((TWR + TCK - 1) / TCK) * TCK;   // the chip's own precharge starts on a clock
			end
			if (t_pre[ba] < t_act[ba] + TRAS) bad("tRAS at the auto precharge");
			open_[ba] = 0;
		end
		4'b0010: for (b = 0; b < 4; b = b + 1) begin open_[b] = 0; t_pre[b] = $time; end
		4'b0001: begin
			refreshes = refreshes + 1; if (!ready) init_ref = init_ref + 1;
			for (b = 0; b < 4; b = b + 1) if (open_[b] || $time < t_pre[b] + TRP) bad("REFRESH, a bank not precharged");
			if (t_ref > 0 && $time < t_ref + TRFC) bad("tRFC, REFRESH to REFRESH");
			t_ref = $time;
		end
		4'b0000: begin
			if (a !== 13'h220 || ba !== 0) bad("mode register: CL2, BL1, single writes expected");
			if ($time < 200000000) bad("mode register before 200 us");
			if (init_ref < 2) bad("mode register before two refreshes");
			if ($time < t_ref + TRFC) bad("tRFC before the mode register");
			ready = 1; t_mrd = $time;
		end
		default: ;
		endcase
	end
end

// CL2: the word leaves tAC after the clock that follows the READ and stays tOH past the next one
always @(posedge clk) begin
	if (r_v) begin
		dq_o_oe <= #(XRET + TOH) 1'b1;
		dq_o    <= #(XRET + TOH) 16'hxxxx;
		dq_o    <= #(XRET + TAC) r_d;
	end else dq_o_oe <= #(XRET + TOH) 1'b0;
end
endmodule
