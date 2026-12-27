// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv on a strict chip at pin level, beside the DE10's text on a lenient one. Each has its own CPU, which runs the
// same bus cycles and waits as t80na does; Layer 2 is open loop and common. From the first cycle on both CPUs must stay in the same
// bus cycle and T-state, every byte must be right, and every Layer 2 byte must be there when it is due. OLD=1 judges the DE10's
// text on the strict chip instead: it must fail, or the chip model does not see the limits this port was made for.
// DMA=2, 3 or 4: the core's DMA, memory to memory, in bus cycles of that many clocks, in the CPU's place.
`timescale 1ps/1ps
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule

// the CPU of tb/de25/zxn_sdram_model.py: M fetch, R read, W write, I idle; its clock is DIV clocks of 112 MHz long
module zxn_cpu #(parameter integer DIV = 4)
(
	input  wire        clk, go,
	input  wire  [4:0] t,             // the coming edge is t; a CPU clock rises at t % DIV = 0
	input  wire  [1:0] kind,          // of the bus cycle pc: 0 M, 1 R, 2 W, 3 I
	input  wire        waitn_i,       // RAM_A_WAIT
	output reg  [31:0] pc = 0,
	output reg   [2:0] ts = 1,
	output wire        req, rd_n,
	output wire        take           // the byte is taken at the coming edge
);
localparam [2:0] MAX = DIV == 4 ? 3'd0 : DIV == 8 ? 3'd1 : DIV == 16 ? 3'd3 : 3'd7;
reg        mreq = 0, rd = 0, wr = 0, req_d = 0, swait = 0;
reg  [2:0] cnt = 0;
wire       r0   = mreq && cnt == MAX && (rd || wr);
wire       rise = go && t % DIV == 0, fall = go && t % DIV == DIV / 2;
wire       hold = waitn_i || swait;
assign     req  = r0 && !req_d, rd_n = !rd;
assign     take = (rise && kind == 0 && ts == 2 && !hold) || (fall && kind == 1 && ts == 3);
always @(posedge clk) begin
	if (rise && !(ts == 2 && hold && kind != 3)) begin
		if (ts == (kind == 0 ? 4 : kind == 3 ? 1 : 3)) begin pc <= pc + 1; ts <= 1; end
		else ts <= ts + 3'd1;
		if (ts == 2 && kind == 0) begin mreq <= 0; rd <= 0; end
	end
	if (fall && kind != 3) begin
		if (ts == 1) begin mreq <= 1; rd <= kind != 2; end
		if (ts == 2 && kind == 2) wr <= 1;
		if (ts == 3 && kind != 0) begin mreq <= 0; rd <= 0; wr <= 0; end
	end
	if (t % 4 == 0) begin req_d <= r0; swait <= DIV == 4 && req && rd; end
	if (t % 4 == 2) cnt <= !mreq ? 3'd0 : cnt == MAX ? MAX : cnt + 3'd1;
end
endmodule

// de25/rtl/dma_a5.vhd between memory and memory; ts is n of its state READ_n or WRITE_n, L the clocks of a bus cycle
module zxn_dma #(parameter integer DIV = 4, L = 2)
(
	input  wire        clk, go,
	input  wire  [4:0] t,
	input  wire  [1:0] kind,
	input  wire        waitn_i,
	output reg  [31:0] pc = 0,
	output reg   [2:0] ts = 1,
	output wire        req, rd_n,
	output wire        take
);
localparam [2:0] MAX = DIV == 4 ? 3'd0 : DIV == 8 ? 3'd1 : DIV == 16 ? 3'd3 : 3'd7;
reg        rds = 0, wrs = 0, wns = 0, req_d = 0, swait = 0;
reg  [2:0] cnt = 0;
wire       rk   = kind == 1, wk = kind == 2, ext = DIV == 8 && ts == 4;      // dma_rw_extend
wire       mreq = rds || wrs || (ext && (rk || wk));
wire       rd   = rk && (rds || ext), wr = wk && (wrs || ext);
wire       r0   = mreq && cnt == MAX && (rd || wr);
wire       rise = go && t % DIV == 0, fall = go && t % DIV == DIV / 2;
wire       hold = waitn_i || swait, stop = ts == 4 && !hold;                 // dma_rw_cancel
assign     req  = r0 && !req_d, rd_n = !rd;
assign     take = rk && ts == 4 && (DIV == 8 ? rise && wns : fall && !hold);
always @(posedge clk) begin
	if (fall) begin rds <= rk && !stop; wrs <= wk && !stop; wns <= !hold; end
	if (rise) begin
		if (kind == 3 || (ts == 4 && wns)) begin pc <= pc + 1; ts <= 1; end
		else if (ts != 4) ts <= ts == 1 ? 3'd6 - L[2:0] : ts + 3'd1;
	end
	if (t % 4 == 0) begin req_d <= r0; swait <= DIV == 4 && req && rd; end
	if (t % 4 == 2) cnt <= !mreq ? 3'd0 : cnt == MAX ? MAX : cnt + 3'd1;
end
endmodule

module zxn_sdram_tb;
parameter integer P = 6000, DO = 3000, DC = 3300, DI = 1500;   // clk_ph; register to pin; SDRAM clock path; pin to register
parameter integer N = 6000, SEED = 1, DIV = 4, L2 = 1, OLD = 0, DMA = 0;   // bus cycles; CPU clock; Layer 2: 0 off, 1 lines, 2 columns
// the one case where a refresh may cost a clock more than the DE10's: judged at its end, not clock by clock. The DMA may be 8 bus
// cycles behind, however long the run: measured with 4000 to 150000 cycles, it does not grow (NOTES, "SDRAM")
localparam LOOSE = DMA != 0 && DIV == 4 && L2 == 2;
localparam integer T = 8928;

reg clk = 0; initial begin #(3 * T); forever #(T/2) clk = ~clk; end
reg clk_ph = 0; always @(clk) clk_ph <= #(P) clk;
reg clk_56 = 0; reg [4:0] t = 0;                 // t: the number of the coming edge; clk_56 rises at the even ones
always @(posedge clk) begin clk_56 = t[0] == 0; t <= t + 5'd1; end
reg locked = 0, go = 0;

// ---- the bus cycles both CPUs run, and what each must read
reg  [1:0] kind [0:N+7]; reg [20:0] ad [0:N+7]; reg [7:0] wd [0:N+7], rx [0:N+7];
reg  [7:0] sh [0:(1<<18)-1];
integer early_hits = 0;   // a Layer 2 request for the line that is still being filled
always @(posedge clk) if (go && dut.b_new && dut.b_same && (dut.b_dir || dut.b_fill)) early_hits = early_hits + 1;
integer i, seed = SEED, bad = 0, nr = 0, nl = 0, k;
function [15:0] pat(input [19:0] n); pat = n[15:0] * 16'd40503 ^ {n[19:16], 12'h5a3}; endfunction
function [7:0] pat8(input [20:0] a); reg [15:0] w; begin w = pat(a[20:1]); pat8 = a[0] ? w[15:8] : w[7:0]; end endfunction
function integer rnd(input integer n); rnd = $unsigned($random(seed)) % n; endfunction
reg [20:0] at = 21'h1000, sa = 0, da = 0, si = 0, di = 0;
initial begin
	for (i = 0; i < (1 << 20); i = i + 1) begin chip.mem[i] = pat(i); chip_u.mem[i] = pat(i); end
	for (i = 0; i < (1 << 18); i = i + 1) sh[i] = pat8(i);
	for (i = 0; i < N + 8; i = i + 1) begin
		k = rnd(7); kind[i] = i < 2 || i >= N ? 2'd3 : k < 3 ? 2'd0 : k == 3 ? 2'd1 : k < 6 ? 2'd2 : 2'd3;
		at = rnd(2) ? at + 21'd1 : rnd(10) < 7 ? 21'h1000 + rnd(512) : rnd(1 << 18);
		wd[i] = $random(seed);
		if (DMA != 0 && i >= 2 && i < N) begin     // blocks of 64 bytes; each address goes up, down or stays
			if (i % 128 == 2) begin sa = rnd(1 << 18); da = rnd(1 << 18); si = rnd(3) - 1; di = rnd(3) - 1; end
			kind[i] = i % 2 ? 2'd2 : 2'd1; at = i % 2 ? da : sa;
			if (i % 2) begin wd[i] = rx[i - 1]; da = da + di; end else sa = sa + si;
		end
		at = at & 21'h3FFFF; ad[i] = at; rx[i] = sh[at];
		if (kind[i] == 2) sh[at] = wd[i];
	end
end
task automatic fail(input string s); begin
	bad = bad + 1; if (bad <= 8) $display("BENCH %s at %0t ps", s, $time);
end endtask

wire [31:0] pc, pc_u; wire [2:0] ts, ts_u; wire req, req_u, rd_n, rd_n_u, take, take_u, w8, w8_u;
wire  [7:0] ado, ado_u, bdo, bdo_u;
generate if (DMA == 0) begin : m
zxn_cpu #(DIV) cpu(.clk(clk), .go(go), .t(t), .kind(kind[pc]), .waitn_i(w8), .pc(pc), .ts(ts), .req(req), .rd_n(rd_n), .take(take));
zxn_cpu #(DIV) cpu_u(.clk(clk), .go(go), .t(t), .kind(kind[pc_u]), .waitn_i(w8_u), .pc(pc_u), .ts(ts_u), .req(req_u), .rd_n(rd_n_u), .take(take_u));
end else begin : m
zxn_dma #(DIV, DMA) dma(.clk(clk), .go(go), .t(t), .kind(kind[pc]), .waitn_i(w8), .pc(pc), .ts(ts), .req(req), .rd_n(rd_n), .take(take));
zxn_dma #(DIV, DMA) dma_u(.clk(clk), .go(go), .t(t), .kind(kind[pc_u]), .waitn_i(w8_u), .pc(pc_u), .ts(ts_u), .req(req_u), .rd_n(rd_n_u), .take(take_u));
end endgenerate

// ---- Layer 2: a request every 16 clocks, its byte due when the next one goes out
reg [20:0] ba = 21'h100000, due = 0, l2x = 0; reg breq = 0, isdue = 0, en;
always @(posedge clk) if (go && t[3:0] == 0) begin
	if (isdue) begin nl = nl + 1; if ((OLD ? bdo_u : bdo) !== pat8(due)) fail("a Layer 2 byte late or wrong"); end
	en = L2 != 0 && rnd(10) != 0; l2x = l2x + (L2 == 2 ? 21'd256 : 21'd1);
	due = 21'h100000 | (rnd(10) != 0 ? (l2x & 21'h3FFFF) : rnd(1 << 18));
	isdue = en; ba <= en ? due : 21'h100000; breq <= breq ^ en;
end

always @(posedge clk) if (go) begin
	if (!OLD && !LOOSE && {pc, ts} !== {pc_u, ts_u}) begin fail($sformatf("cycle %0d T%0d, the DE10's %0d T%0d", pc, ts, pc_u, ts_u)); if (bad > 8) finish_; end
	if (OLD ? take_u : take) begin
		nr = nr + 1;
		if ((OLD ? ado_u : ado) !== rx[OLD ? pc_u : pc]) fail($sformatf("cycle %0d read %h, wanted %h", OLD ? pc_u : pc, OLD ? ado_u : ado, rx[OLD ? pc_u : pc]));
	end
	if (!OLD && take_u && ado_u !== rx[pc_u]) fail("the DE10's text on its lenient chip");
	if ((OLD ? pc_u : pc) >= N) finish_;
end

// ---- the controllers, the pins and the chips: {nRAS nCAS nWE DQMH DQML BA A}
wire [15:0] dq, dq_u; wire [12:0] A, A_u; wire [1:0] BA, BA_u; wire nWE, nRAS, nCAS, QH, QL, nWE_u, nRAS_u, nCAS_u, QH_u, QL_u, ready;
sdram dut(.clk(clk), .clk_ph(clk_ph), .clk_56(clk_56), .init(~locked), .ready(ready), .SDRAM_A(A), .SDRAM_DQ(dq), .SDRAM_BA(BA), .SDRAM_DQML(QL), .SDRAM_DQMH(QH),
	.SDRAM_nWE(nWE), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nCS(), .SDRAM_CKE(), .SDRAM_CLK(), .RAM_A_ADDR(ad[pc]), .RAM_A_REQ(req), .RAM_A_RD_n(rd_n),
	.RAM_A_DI(wd[pc]), .RAM_A_DO(ado), .RAM_A_WAIT(w8), .RAM_B_ADDR(ba), .RAM_B_REQ(breq), .RAM_B_DO(bdo));
sdram_up up(.clk(clk), .init(~locked), .SDRAM_A(A_u), .SDRAM_DQ(dq_u), .SDRAM_BA(BA_u), .SDRAM_DQML(QL_u), .SDRAM_DQMH(QH_u),
	.SDRAM_nWE(nWE_u), .SDRAM_nCAS(nCAS_u), .SDRAM_nRAS(nRAS_u), .SDRAM_nCS(), .SDRAM_CKE(), .SDRAM_CLK(), .RAM_A_ADDR(ad[pc_u]), .RAM_A_REQ(req_u), .RAM_A_RD_n(rd_n_u),
	.RAM_A_DI(wd[pc_u]), .RAM_A_DO(ado_u), .RAM_A_WAIT(w8_u), .RAM_B_ADDR(ba), .RAM_B_REQ(breq), .RAM_B_DO(bdo_u));
reg [19:0] pin = 20'hE0000, pin_u = 20'hE0000;
always @(nRAS, nCAS, nWE, QH, QL, BA, A) pin <= #(DO) {nRAS, nCAS, nWE, QH, QL, BA, A};
always @(nRAS_u, nCAS_u, nWE_u, QH_u, QL_u, BA_u, A_u) pin_u <= #(DO) {nRAS_u, nCAS_u, nWE_u, QH_u, QL_u, BA_u, A_u};
reg [15:0] o_p = 16'hzzzz, o_u = 16'hzzzz;
always @(dut.dq_oe, dut.dq_o) o_p <= #(DO) dut.dq_oe ? dut.dq_o : 16'hzzzz;
always @(up.dq_r) o_u <= #(DO) up.dq_r;
wire [15:0] c = o_p, cu = o_u;
reg sdclk = 0, sdclk_u = 0;
always @(clk_ph) sdclk <= #(DC) clk_ph;
always @(clk) sdclk_u <= #(DC) ~clk;
zxn_sdram_model #(.CL(3), .NEW(1), .REF_GAP(LOOSE ? 62400000 : 15600000)) chip(.clk(sdclk), .cs_n(1'b0), .ras_n(pin[19]), .cas_n(pin[18]), .we_n(pin[17]), .dqm(pin[16:15]), .ba(pin[14:13]), .a(pin[12:0]), .dq(c));
zxn_sdram_model #(.CL(2), .NEW(0), .STRICT(OLD), .STRICT_INIT(0)) chip_u(.clk(sdclk_u), .cs_n(1'b0), .ras_n(pin_u[19]), .cas_n(pin_u[18]), .we_n(pin_u[17]),
	.dqm(pin_u[16:15]), .ba(pin_u[14:13]), .a(pin_u[12:0]), .dq(cu));
reg en_f = 0, en_u = 0; reg [15:0] d_f, d_u;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
always @(chip_u.en, chip_u.drv) begin en_u <= #(DI) chip_u.en; d_u <= #(DI) chip_u.drv; end
assign dq = en_f ? d_f : 16'hzzzz;
assign dq_u = en_u ? d_u : 16'hzzzz;

// one edge of the chip's clock before the core's first: the pins' power-up level counts
initial begin #1 pin = {nRAS, nCAS, nWE, QH, QL, BA, A}; #T sdclk = 1; #(T/2) sdclk = 0; end
initial begin
	#(8 * T + 1234 + ($unsigned(SEED) % 97) * 91) locked = 1;
	wait (ready && up.mode == 0 && up.reset == 0);
	// both controllers from the same refresh count, at an edge that begins a round of all the clocks
	@(posedge clk); while (!(t == 31 && dut.state == 0 && up.state == 0)) @(posedge clk);
	#1 dut.rfsh_cnt = 0; up.rfsh_cnt = 0; go = 1;
end
task finish_; begin
	if (LOOSE) $display("DMA %0d: %0d bus cycles behind the DE10's text after %0d", DMA, pc_u - pc, pc);
	if (LOOSE && (pc_u > pc + 8 || pc > pc_u + 8)) fail($sformatf("%0d bus cycles behind the DE10's text", pc_u - pc));
	if (OLD ? chip_u.errors == 0 : chip.refreshes < 8 + ($time - 64'd220000000) / 7812500) fail("too few refreshes, or no chip limit broken");
	if (!OLD) for (i = 0; i < (1 << 18); i = i + 2) if (chip.mem[i >> 1] !== {sh[i + 1], sh[i]}) begin fail($sformatf("word %h at the end", i)); i = 1 << 18; end
	if (bad == 0 && chip.errors == 0 && chip_u.errors == 0)
		$display("PASS P %0d DC %0d DI %0d, CPU clock %0d, DMA %0d, Layer 2 %0d: %0d bytes read, %0d Layer 2 bytes, longest refresh gap %0d ns, %0d hits on a line not full", P, DC, DI, DIV, DMA, L2, nr, nl, chip.worst / 1000, early_hits);
	else $display("FAIL P %0d DC %0d DI %0d, CPU clock %0d, DMA %0d, Layer 2 %0d: %0d bad, chip %0d, DE10's chip %0d", P, DC, DI, DIV, DMA, L2, bad, chip.errors, chip_u.errors);
	$finish;
end endtask
initial begin #(64'd60000 * T); #(64'd200 * N * T); $display("FAIL: the bench did not finish"); $finish; end
endmodule
