// SPDX-License-Identifier: GPL-3.0-or-later
// The on-board chip for the Game & Watch benches: the S32X port's strict SDRAM model (IS42VM16320G-6 figures) plus
// full-page bursts: a READ goes on, wrapping in its page, until a PRECHARGE, BURST STOP, READ or WRITE ends it.
`timescale 1ps/1ps
module gnw_sdram_model
#(
	parameter TCK       = 10171,  // ps, the chip's clock period
	parameter TAC       = 8000,   // access time from the edge CL-1 after READ, CL2
	parameter TOH       = 2500,
	parameter TLZ       = 1000,
	parameter THZ       = 8000,
	parameter XRET      = 3000,   // chip pins -> FPGA pins, read data
	parameter DIN       = 1000,   // FPGA pins -> chip pins, command/address/write data
	parameter TRCD      = 18000,
	parameter TRP       = 18000,
	parameter TRC       = 60000,
	parameter TRAS      = 42000,
	parameter TRRD      = 12000,
	parameter TWR       = 15000,
	parameter TRFC      = 80000,
	parameter TIS       = 1500,
	parameter TIH       = 1000,
	parameter TCK2      = 10000,  // the shortest clock at CL2
	parameter TPWR      = 100000000,// from power-up to the first command
	parameter NO_TRAS_LOCKOUT = 0, // 1: auto precharge starts after the access whatever tRAS says (counted)
	parameter COL_BITS  = 10,
	parameter ROWS      = 2048,
	parameter SEED      = 1,      // never-written words read as a hash of SEED and the index; noise from SEED
	parameter WLOG      = 1 << 22 // writes remembered for the bench's final memory comparison
)
(
	input        clk,
	input [12:0] a,
	input  [1:0] ba,
	input        ncs, nras, ncas, nwe,
	input        dqml, dqmh,
	inout [15:0] dq
);

localparam NW = 4 * ROWS * (1 << COL_BITS);

reg [15:0] mem [0:NW-1];
time       t_act [0:3], t_pre [0:3];
time       t_ref, t_lact;
reg        open [0:3];
reg [12:0] orow [0:3];
reg  [2:0] cl;
integer    rs = SEED;

integer n_act=0, n_rd=0, n_wr=0, n_ref=0, n_pre=0, n_mode=0, n_emode=0, n_ref_pre_mrs=0, n_ap=0, n_tras_dep=0;
integer v_setup=0, v_hold=0, v_trcd=0, v_trp=0, v_trp_ref=0, v_trc=0, v_trfc=0, v_trrd=0, v_tras=0;
integer v_rmask=0, v_twr=0;
time    t_wr [0:3];
integer v_cl2=0, v_mrd=0, v_mrs_rp=0, v_pwr=0;
time    t_mrs = 0, max_ref = 0;
integer v_noact=0, v_actopen=0, v_refopen=0, v_dqclash=0;
time    min_rrd = 0;
integer nwlog = 0;
integer wlog [0:WLOG-1];

reg [12:0] a_d; reg [1:0] ba_d; reg ncs_d, nras_d, ncas_d, nwe_d, dqml_d, dqmh_d; reg [15:0] dq_d;
always @(a)    a_d    <= #DIN a;
always @(ba)   ba_d   <= #DIN ba;
always @(ncs)  ncs_d  <= #DIN ncs;
always @(nras) nras_d <= #DIN nras;
always @(ncas) ncas_d <= #DIN ncas;
always @(nwe)  nwe_d  <= #DIN nwe;
always @(dqml) dqml_d <= #DIN dqml;
always @(dqmh) dqmh_d <= #DIN dqmh;
always @(dq)   dq_d   <= #DIN dq;
// a pin that never moves (nCS here is always low) wakes none of the above
initial #1 begin a_d = a; ba_d = ba; ncs_d = ncs; nras_d = nras; ncas_d = ncas; nwe_d = nwe; dqml_d = dqml; dqmh_d = dqmh; end

time t_chg = 0, t_edge = 0;
always @(a_d or ba_d or ncs_d or nras_d or ncas_d or nwe_d or dqml_d or dqmh_d) begin
	if(t_edge > 0 && $time - t_edge < TIH) v_hold = v_hold + 1;
	t_chg = $time;
end

reg [15:0] dq_out = 0;
reg        dq_oe = 0;
assign dq = dq_oe ? dq_out : 16'bz;

integer i;
initial begin
	for(i = 0; i < 4; i = i + 1) begin t_act[i] = 0; t_pre[i] = 0; t_wr[i] = 0; open[i] = 0; orow[i] = 0; end
	t_ref = 0; t_lact = 0; cl = 2;
end

function integer idx(input [1:0] b, input [12:0] r, input [9:0] c);
	idx = ((b * ROWS + r) << COL_BITS) + (c & ((1 << COL_BITS) - 1));
endfunction

function [15:0] hash(input integer x);
	reg [31:0] h;
	begin
		h = x ^ SEED; h = h * 32'h9E3779B1; h = h ^ (h >> 15); h = h * 32'h85EBCA77; h = h ^ (h >> 13);
		hash = h[15:0];
	end
endfunction

// the word at bank b, row r, column c as a READ would return it
function [15:0] peek(input [1:0] b, input [12:0] r, input [9:0] c);
	integer x;
	reg [15:0] v;
	begin
		x = idx(b, r, c); v = mem[x];
		if(^v[7:0] === 1'bx)  v[7:0]  = hash(x);
		if(^v[15:8] === 1'bx) v[15:8] = hash(x) >> 8;
		peek = v;
	end
endfunction

// The bus is driven from tLZ, the previous word held to tOH, this one valid from tAC to tOH after the next edge;
// released tHZ after that unless a later READ still drives it (back-to-back reads, which the original model lacked).
time oe_until = 0;
integer oe_tick = 0, oe_seq = 0;
always @(oe_tick) if($time >= oe_until) dq_oe = 0;
task drive_read(input [15:0] word, input [2:0] lat);
	time t0;
	reg [15:0] n1, n2;
	begin
		t0 = (lat - 1) * TCK + XRET;
		n1 = $random(rs); n2 = $random(rs);
		dq_oe  <= #(t0 + TLZ) 1'b1;
		dq_out <= #(t0 + TOH) n1;
		dq_out <= #(t0 + TAC) word;
		dq_out <= #(t0 + TCK + TOH) n2;
		if($time + t0 + TCK + THZ > oe_until) oe_until = $time + t0 + TCK + THZ;
		oe_seq = oe_seq + 1;
		oe_tick <= #(t0 + TCK + THZ) oe_seq;
	end
endtask

time t, tp;
integer b, x;
reg [5:0] rdp = 0;
reg [15:0] v;
reg        full = 0, rb_on = 0;   // the mode register's burst length is a full page; a burst is running
reg  [1:0] rb_b;
reg  [9:0] rb_c;
integer    n_burst = 0;           // words a burst delivered after its first
always @(posedge clk) begin
	t = $time;
	b = ba_d;
	if(!ncs_d) case({nras_d, ncas_d, nwe_d})
		3'b010: if(a_d[10] || ba_d == rb_b) rb_on = 0;
		3'b110, 3'b101, 3'b100: rb_on = 0;
		default: ;
	endcase
	if(rb_on) begin
		rb_c = rb_c + 1'd1;
		n_burst = n_burst + 1;
		drive_read(peek(rb_b, orow[rb_b], rb_c), cl);
	end
	if(t - t_chg < TIS && t_chg > 0) v_setup = v_setup + 1;
	t_edge = t;
	// a READ's word leaves cl clocks after it; DQM high two clocks before that masks it
	rdp = {rdp[4:0], 1'b0};
	if(rdp[cl-2] && cl > 2 && (dqml_d || dqmh_d)) v_rmask = v_rmask + 1;
	if(!ncs_d && {nras_d, ncas_d, nwe_d} != 3'b111) begin
		if(t < TPWR) v_pwr = v_pwr + 1;
		if(t_mrs > 0 && t - t_mrs < 2 * TCK) v_mrd = v_mrd + 1;
	end
	if(!ncs_d) case({nras_d, ncas_d, nwe_d})
		3'b011: begin // ACTIVE
			n_act = n_act + 1;
			if(open[b]) v_actopen = v_actopen + 1;
			if(t - t_act[b] < TRC && t_act[b] > 0) begin
				v_trc = v_trc + 1;
				if(v_trc < 4) $display("model %m: tRC, ACTIVE at %0t, bank %0d's last at %0t", t, b, t_act[b]);
			end
			if(t - t_pre[b] < TRP && t_pre[b] > 0) begin
				v_trp = v_trp + 1;
				if(v_trp < 4) $display("model %m: tRP, ACTIVE at %0t, bank %0d precharged at %0t", t, b, t_pre[b]);
			end
			if(t - t_ref < TRFC && t_ref > 0) v_trfc = v_trfc + 1;
			if(t_lact > 0) begin
				if(t - t_lact < TRRD) v_trrd = v_trrd + 1;
				if(min_rrd == 0 || t - t_lact < min_rrd) min_rrd = t - t_lact;
			end
			open[b] = 1; orow[b] = a_d; t_act[b] = t; t_lact = t;
		end
		3'b101, 3'b100: begin // READ, WRITE
			if(!open[b]) v_noact = v_noact + 1;
			if(t - t_act[b] < TRCD) v_trcd = v_trcd + 1;
			x = idx(b, orow[b], a_d[9:0]);
			tp = nwe_d ? t + TCK : t + TWR; // where the internal precharge would start without a tRAS lockout
			if(nwe_d) begin
				n_rd = n_rd + 1; rdp[0] = 1;
				if(cl == 2 && (dqml_d || dqmh_d)) v_rmask = v_rmask + 1;
				if(cl == 2 && TCK < TCK2) v_cl2 = v_cl2 + 1;
				drive_read(peek(b, orow[b], a_d[9:0]), cl);
				rb_on = full && !a_d[10]; rb_b = b; rb_c = a_d[9:0];
			end
			else begin
				n_wr = n_wr + 1; t_wr[b] = t;
				if(dq_oe) begin
					v_dqclash = v_dqclash + 1;
					if(v_dqclash < 4) $display("model %m: WRITE at %0t while the chip drives DQ (bank %0d)", t, b);
				end
				v = mem[x];
				if(!dqml_d) v[7:0]  = dq_d[7:0];
				if(!dqmh_d) v[15:8] = dq_d[15:8];
				mem[x] = v;
				if(nwlog < WLOG) begin wlog[nwlog] = x; nwlog = nwlog + 1; end
			end
			if(a_d[10]) begin
				n_ap = n_ap + 1;
				if(tp < t_act[b] + TRAS) begin
					n_tras_dep = n_tras_dep + 1;
					if(NO_TRAS_LOCKOUT) v_tras = v_tras + 1;
				end
				t_pre[b] = (NO_TRAS_LOCKOUT || tp > t_act[b] + TRAS) ? tp : t_act[b] + TRAS;
				open[b] = 0;
			end
		end
		3'b010: begin // PRECHARGE
			n_pre = n_pre + 1;
			for(i = 0; i < 4; i = i + 1) if(a_d[10] || i == b) begin
				if(open[i] && t - t_act[i] < TRAS) v_tras = v_tras + 1;
				if(open[i] && t_wr[i] > 0 && t - t_wr[i] < TWR) v_twr = v_twr + 1;
				if(open[i]) t_pre[i] = t;
				open[i] = 0;
			end
		end
		3'b001: begin // AUTO REFRESH
			n_ref = n_ref + 1;
			if(n_pre > 0 && n_mode == 0) n_ref_pre_mrs = n_ref_pre_mrs + 1;
			for(i = 0; i < 4; i = i + 1) begin
				if(open[i]) v_refopen = v_refopen + 1;
				if(t - t_pre[i] < TRP && t_pre[i] > 0) begin
					v_trp_ref = v_trp_ref + 1;
					if(v_trp_ref < 4) $display("model %m: tRP, REFRESH at %0t, bank %0d precharged at %0t", t, i, t_pre[i]);
				end
			end
			if(t - t_ref < TRFC && t_ref > 0) v_trfc = v_trfc + 1;
			if(n_mode > 0 && t_ref > 0 && t - t_ref > max_ref) max_ref = t - t_ref;
			t_ref = t;
		end
		3'b000: begin // LOAD MODE (BA 0) or LOAD EXTENDED MODE (BA 2)
			if(b == 2) n_emode = n_emode + 1;
			else begin n_mode = n_mode + 1; cl = a_d[6:4]; full = a_d[2:0] == 3'd7; t_mrs = t; end
			for(i = 0; i < 4; i = i + 1) if(open[i] || (t_pre[i] > 0 && t - t_pre[i] < TRP)) v_mrs_rp = v_mrs_rp + 1;
			if(t_ref > 0 && t - t_ref < TRFC) v_trfc = v_trfc + 1;
		end
		default: ;
	endcase
end

task report(input [8*8-1:0] name);
	begin
		$display("model %0s: ACT %0d RD %0d WR %0d REF %0d PRE %0d MRS %0d (CL%0d) EMRS %0d, REF between PRE and the first MRS %0d",
			name, n_act, n_rd, n_wr, n_ref, n_pre, n_mode, cl, n_emode, n_ref_pre_mrs);
		$display("model %0s: violations tRCD %0d tRP(ACTIVE) %0d tRC %0d tRFC %0d tRRD %0d (shortest ACT-ACT %0d ps) setup %0d hold %0d",
			name, v_trcd, v_trp, v_trc, v_trfc, v_trrd, min_rrd, v_setup, v_hold);
		$display("model %0s: rd/wr-no-act %0d act-open %0d ref-open %0d write-while-chip-drives %0d, REFRESH inside tRP of a bank's precharge %0d",
			name, v_noact, v_actopen, v_refopen, v_dqclash, v_trp_ref);
		$display("model %0s: CL2 reads below its clock rating %0d, tMRD %0d, tRP before MRS %0d, before the power-up wait %0d, longest refresh gap %0d ps",
			name, v_cl2, v_mrd, v_mrs_rp, v_pwr, max_ref);
		$display("model %0s: tRAS %0d tWR %0d before PRECHARGE, reads masked by DQM %0d", name, v_tras, v_twr, v_rmask);
		$display("model %0s: auto-precharge accesses %0d, of which precharge before tRAS without lockout %0d%0s",
			name, n_ap, n_tras_dep, NO_TRAS_LOCKOUT ? " (NO_TRAS_LOCKOUT: counted as violations)" : " (lockout assumed)");
	end
endtask

// every rule but the rated CL2 clock, which report() shows
function integer errors(input integer dummy);
	errors = v_setup + v_hold + v_trcd + v_trp + v_trp_ref + v_trc + v_trfc + v_trrd + v_tras + v_noact + v_actopen
		+ v_refopen + v_rmask + v_twr + v_dqclash + v_mrd + v_mrs_rp + v_pwr;
endfunction

endmodule
