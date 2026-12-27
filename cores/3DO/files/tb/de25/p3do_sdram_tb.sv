// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  p3do_sdram_tb.sv -- bench of the 3DO core's SDRAM controller (p3do_sdram.sh)
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================


// Upstream's controller (module sdram_up, made by the script) and de25/rtl/sdram_a5.sv get the same bus cycles, each with
// its own chip. Both must return what was written, at the clk_sys edge that ends the bus cycle; the DE25 form must
// break no limit of the chip, and upstream's must break tRRD (the control: the model sees it).
`timescale 1ns/1ps

// An IS42VM16320G by clock edges: CL2, bursts of one. Its data is on the bus from the second edge after the READ for one
// clock, which stands for the pads and the board (a word is sampled 2.5 clocks after that READ's edge).
module p3do_chip #(parameter integer TRCD = 18, TRP = 18, TRAS = 42, TRC = 60, TRRD = 12, TRFC = 80, TWR = 15) (
	input  wire        clk, ncs, nras, ncas, nwe, dqml, dqmh,
	input  wire [1:0]  ba,
	input  wire [12:0] a,
	inout  wire [15:0] dq
);
reg [15:0] mem [bit [24:0]];
bit        open [4];
bit [12:0] row [4];
realtime   t_act [4], t_pre [4], t_wr [4], t_ref = -1000, t_last = -1000, t_maxref = 0;
integer    v_rcd = 0, v_rp = 0, v_ras = 0, v_rc = 0, v_rrd = 0, v_rfc = 0, v_wr = 0, v_state = 0, n_ref = 0, n_ref_init = 0, n_act = 0;
bit        moded = 0, all_pre = 0;
reg [15:0] p_d = 0, p2_d = 0, q = 0;
bit        p_v = 0, p2_v = 0, oe = 0;
realtime   t;
assign dq = oe ? q : 16'hzzzz;
initial for (int i = 0; i < 4; i++) begin t_act[i] = -1000; t_pre[i] = -1000; t_wr[i] = -1000; end

function automatic [15:0] peek(input bit [24:0] x);
	return mem.exists(x) ? mem[x] : 16'(x * 25'd40503) ^ 16'(x >> 9);
endfunction

always @(posedge clk) begin
	t   = $realtime;
	oe <= p2_v; q <= p2_d; p2_v <= p_v; p2_d <= p_d; p_v <= 0;
	if (!ncs) case ({nras, ncas, nwe})
		3'b011: begin
			n_act++;
			if (open[ba] || !moded) v_state++;
			if (t - t_pre[ba] < TRP) v_rp++;
			if (t - t_act[ba] < TRC) v_rc++;
			if (t - t_last < TRRD) v_rrd++;
			if (t - t_ref < TRFC) v_rfc++;
			open[ba] = 1; row[ba] = a; t_act[ba] = t; t_last = t;
		end
		3'b101: begin
			if (!open[ba]) v_state++;
			if (t - t_act[ba] < TRCD) v_rcd++;
			p_v <= 1; p_d <= peek({ba, row[ba], a[9:0]});
		end
		3'b100: begin
			if (!open[ba] || oe || p2_v) v_state++;
			if (t - t_act[ba] < TRCD) v_rcd++;
			mem[{ba, row[ba], a[9:0]}] = {dqmh ? 8'(peek({ba, row[ba], a[9:0]}) >> 8) : dq[15:8], dqml ? 8'(peek({ba, row[ba], a[9:0]})) : dq[7:0]};
			t_wr[ba] = t;
		end
		3'b010: for (int i = 0; i < 4; i++) if (a[10] || ba == i) begin
			if (open[i] && t - t_act[i] < TRAS) v_ras++;
			if (open[i] && t - t_wr[i] < TWR) v_wr++;
			open[i] = 0; t_pre[i] = t; all_pre |= a[10];
		end
		3'b001: begin
			for (int i = 0; i < 4; i++) begin if (open[i]) v_state++; if (t - t_pre[i] < TRP) v_rp++; end
			if (t - t_ref < TRFC) v_rfc++;
			if (n_ref > 0 && moded && t - t_ref > t_maxref) t_maxref = t - t_ref;
			t_ref = t; n_ref++;
			if (!moded && all_pre) n_ref_init++;
		end
		3'b000: begin
			if (t - t_ref < TRFC) v_rfc++;
			if (a != 13'b000_1_00_010_0_000 || !all_pre) v_state++;
			moded = 1;
		end
		default: ;
	endcase
end
function automatic integer total(); return v_rcd + v_rp + v_ras + v_rc + v_rrd + v_rfc + v_wr + v_state; endfunction
endmodule

module p3do_sdram_tb;
parameter integer N = 100000;
reg clk = 0, clk_sys = 0, clk_sdr = 0, locked = 0, init = 0;
initial forever begin clk = 1; clk_sdr = 0; clk_sys = ~clk_sys; #5; clk = 0; clk_sdr = 1; #5; end

reg  [22:2] la = 0, ra = 0;
reg   [1:0] lwe = 0, rwe = 0;
reg         lras = 0, rras = 0, ph1 = 0;
reg   [3:0] lcode = 0, rcode = 0;
reg  [31:0] din = 0;
wire [31:0] do_n, do_u;

wire [15:0] ndq, udq;
wire [12:0] na, ua;
wire  [1:0] nba, uba;
wire nml, nmh, ncs, nwe, nras, ncas, nck, ncke, uml, umh, ucs, uwe, uras, ucas, uck, ucke;
sdram    dut (.SDRAM_DQ(ndq), .SDRAM_A(na), .SDRAM_DQML(nml), .SDRAM_DQMH(nmh), .SDRAM_BA(nba), .SDRAM_nCS(ncs), .SDRAM_nWE(nwe),
	.SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_CLK(nck), .SDRAM_CKE(ncke), .init(init), .clk(clk), .clk_sdr(clk_sdr), .locked(locked),
	.sync(ph1), .laddr(la), .lwe(lwe), .lras(lras), .lcode(lcode), .raddr(ra), .rwe(rwe), .rras(rras), .rcode(rcode),
	.din(din), .dout(do_n), .rfs(1'b0));
sdram_up up  (.SDRAM_DQ(udq), .SDRAM_A(ua), .SDRAM_DQML(uml), .SDRAM_DQMH(umh), .SDRAM_BA(uba), .SDRAM_nCS(ucs), .SDRAM_nWE(uwe),
	.SDRAM_nRAS(uras), .SDRAM_nCAS(ucas), .SDRAM_CLK(uck), .SDRAM_CKE(ucke), .init(init), .clk(clk),
	.sync(ph1), .laddr(la), .lwe(lwe), .lras(lras), .lcode(lcode), .raddr(ra), .rwe(rwe), .rras(rras), .rcode(rcode),
	.din(din), .dout(do_u), .rfs(1'b0));
p3do_chip nchip (.clk(nck), .ncs(ncs), .nras(nras), .ncas(ncas), .nwe(nwe), .dqml(nml), .dqmh(nmh), .ba(nba), .a(na), .dq(ndq));
p3do_chip uchip (.clk(uck), .ncs(ucs), .nras(uras), .ncas(ucas), .nwe(uwe), .dqml(uml), .dqmh(umh), .ba(uba), .a(ua), .dq(udq));

// ---- the bus: PHASE1 and PHASE2 of two clk_sys each; an ownership change adds a PHASE2 with no code first ----
typedef enum {IDLE, START, READ, WRITE, CWRITE, REFR, HIDDEN} op_t;
op_t        op = IDLE;
bit         open = 0, fresh = 0, first_ref = 0, halt = 0;
integer     ext = 0, refs = 0, ph = 7, cyc = 0, errors = 0, reads = 0, aborts = 0, u_bad = 0;
reg  [22:2] base = 0;
reg  [15:0] ref_mem [bit [21:0]];     // {half, laddr}
reg  [31:0] want;

function automatic [15:0] word(input bit half, input [22:2] x);
	bit [24:0] c;
	c = {1'b0, half, 1'b0, x, 1'b0};  // the chip's {bank, row, column} of rtl/sdram.sv: row addr[22:11], column addr[10:1]
	return ref_mem.exists({half, x}) ? ref_mem[{half, x}] : 16'(c * 25'd40503) ^ 16'(c >> 9);
endfunction
task automatic put(input bit half, input [22:2] x, input [1:0] be, input [15:0] v);
	reg [15:0] o;
	o = word(half, x);
	ref_mem[{half, x}] = {be[1] ? v[15:8] : o[15:8], be[0] ? v[7:0] : o[7:0]};
endtask

always @(posedge clk_sys) if (!(nchip.moded && dut.ready && up.init_done && !init)) begin
	{lras, rras, lcode, rcode, lwe, rwe} <= 0; ph1 <= 0;
	ph = 7; op = IDLE; open = 0; fresh = 0; refs = 0; ext = 0;
end
else begin
	// the reference takes a write at the end of the phase that carries it
	if (lcode == 2 && lras && (ph == 1 || ph == 3)) begin put(0, la, lwe, din[31:16]); put(1, ra, rwe, din[15:0]); end
	// the end of a bus cycle: check it, then choose the next
	if (ext == 0 && ph == 3) begin
		if (op == READ) begin
			want = {word(0, la), word(1, ra)}; reads++;
			if (do_n !== want) begin errors++; if (errors < 10) $display("FAIL read %h at %0t: %h, expected %h", la, $time, do_n, want); end
			if (do_u !== want) u_bad++;
		end
		if (op == START) begin open = 1; fresh = 1; end
		else if (op == READ || op == WRITE || op == CWRITE) fresh = 0;
		cyc++;
		if (halt) begin open = 0; op = IDLE; refs = 0; end
		else if (op == REFR && refs > 0) refs--;
		else if (open && ($urandom % (fresh ? 6 : 4) != 0)) op = ($urandom % 2) ? READ : ($urandom % 2) ? WRITE : CWRITE;
		else begin
			if (open && fresh) aborts++;
			open = 0;
			ext  = ($urandom % 2) ? 2 : 0;
			case ($urandom % 5)
				0:       op = IDLE;
				1:       op = HIDDEN;
				2:       begin op = REFR; refs = 2; first_ref = 1; ext = 2; end
				default: begin op = START; base = 21'($urandom); end
			endcase
		end
	end
	if (ext != 0) begin
		ext--;
		{lras, rras, lcode, rcode, lwe, rwe} <= 0; ph1 <= 0;
		ph = 3; if (ext == 0) ph = 7;      // the next edge starts PHASE1
	end
	else begin
		if (ph == 7) ph = 0; else ph = (ph + 1) & 3;
	end
	if (!(ext != 0 || ph == 7)) begin
		ph1   <= ph < 2;
		lwe   <= 0; rwe <= 0; lcode <= 0; rcode <= 0;
		lras  <= (op == READ || op == WRITE || op == CWRITE) || (op == START && ph >= 2) || (op == REFR && (ph >= 2 || !first_ref));
		rras  <= (op == READ || op == WRITE || op == CWRITE) || (op == START && ph >= 2) || (op == REFR && (ph >= 2 || !first_ref));
		if (ph == 0 && op != START) begin la <= {base[22:11], 9'($urandom)}; ra <= {base[22:11], 9'($urandom)}; end
		if (ph == 0) din <= $urandom;
		case (op)
			START:  if (ph >= 2) begin lcode <= 8; rcode <= 8; la <= base; ra <= base; end
			READ:   if (ph < 2)  begin lcode <= 1; rcode <= 1; end
			WRITE:  if (ph >= 2) begin lcode <= 2; rcode <= 2; lwe <= 2'($urandom); rwe <= 2'($urandom); end
			CWRITE: begin
				lcode <= 2; rcode <= 2; lwe <= 3; rwe <= 3;
				if (ph == 2) begin la <= {base[22:11], 9'($urandom)}; ra <= {base[22:11], 9'($urandom)}; din <= $urandom; end
			end
			REFR:   if (ph >= 2) begin lcode <= first_ref ? 4'hC : 4'h4; rcode <= first_ref ? 4'hC : 4'h4; end
			        else if (!first_ref) begin lcode <= 4; rcode <= 4; end
			HIDDEN: if (ph >= 2) begin lcode <= 2; rcode <= 2; end
			default: ;
		endcase
		if (op == REFR && ph == 3) first_ref = 0;
	end
end
initial begin
	repeat (20) @(posedge clk); locked = 1;
	wait (cyc > N/2);
	// a reset from the menu starts the initialisation again; what was written stays
	halt = 1; repeat (40) @(posedge clk_sys); init = 1; repeat (100) @(posedge clk); init = 0; repeat (400) @(posedge clk); halt = 0;
	wait (cyc > N);
	$display("DE25: tRRD %0d tRAS %0d tRCD %0d tRP %0d tRC %0d tRFC %0d tWR %0d state %0d; %0d opens, %0d refreshes, %0d before the mode, longest gap %0.0f ns",
		nchip.v_rrd, nchip.v_ras, nchip.v_rcd, nchip.v_rp, nchip.v_rc, nchip.v_rfc, nchip.v_wr, nchip.v_state, nchip.n_act, nchip.n_ref, nchip.n_ref_init, nchip.t_maxref);
	$display("DE10: tRRD %0d tRAS %0d tRCD %0d tRP %0d tRC %0d tRFC %0d tWR %0d state %0d; %0d wrong reads",
		uchip.v_rrd, uchip.v_ras, uchip.v_rcd, uchip.v_rp, uchip.v_rc, uchip.v_rfc, uchip.v_wr, uchip.v_state, u_bad);
	$display("%s p3do_sdram: %0d bus cycles, %0d reads, %0d rows opened and not used, %0d wrong",
		(errors == 0 && nchip.total() == 0 && nchip.n_ref_init >= 2 && reads > N/10 && aborts > N/100 && uchip.v_rrd > 0) ? "PASS" : "FAIL",
		cyc, reads, aborts, errors);
	$finish;
end
endmodule
