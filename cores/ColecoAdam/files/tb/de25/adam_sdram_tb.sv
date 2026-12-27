// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.sv with MISTER_DE25 on a strict chip at pin level, beside upstream's text (module sdram_de10) on a lenient one
// (tb/de25/adam_sdram.sh). A download through a model of the OCRAM lane, then Z80-shaped traffic on both channels: every
// byte must be right at the edge where the CPU takes it, and `ready` and the data must match upstream's on every clock.
`timescale 1ps/1ps
module adam_sdram_tb;
parameter integer T = 23438, P = 19400;              // clk_sys period; SDRAM clock phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk_sys's; pin to register
parameter integer GAP = 5, NOWAIT = 0, N = 20000, NDL = 6000, SEED = 1, T_AC = 6000;

reg clk = 0; always #(T/2) clk = ~clk;
reg sdclk = 0; always @(clk) sdclk <= #(P + DC) clk;

reg         init = 1, rd0 = 0, wr0 = 0, rd1 = 0, wr1 = 0;
reg  [24:0] a0 = 0, a1 = 25'h400000;
reg   [7:0] d0 = 0, d1 = 0;
reg         dl = 0, iow = 0, wr = 0, strobe = 0;     // dl: ioctl_download; iow: ioctl_wr
reg  [24:0] ioa = 25'h1ffffff;
reg   [7:0] iod = 0, lane_d = 0;
wire  [7:0] q0, q1, r0, r1;
wire        rdy0, rdy1, srdy0, srdy1;
wire        lwait = dl & ~rdy0 & (NOWAIT == 0);       // ColecoAdam.sv's ioctl_wait

wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, CKE;
sdram dut(.init(init), .clk(clk), .SDRAM_DQ(dqf), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA),
	.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(CKE),
	.ch0_addr(dl ? ioa : a0), .ch0_rd(rd0 & ~dl), .ch0_wr(dl ? iow : wr0), .ch0_din(dl ? iod : d0), .ch0_dout(q0), .ch0_ready(rdy0),
	.ch1_addr(a1), .ch1_rd(rd1), .ch1_wr(wr1), .ch1_din(d1), .ch1_dout(q1), .ch1_ready(rdy1));

// the pins, delayed to and from the chip
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_out) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_out; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
// a refresh is due every 333 clocks and forced at 666: 15.6 us, and up to two slots more
adam_sdram_model #(.T_AC(T_AC), .REF_GAP(16100000)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p),
	.we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

// ---- upstream's text: its own chip, on ~clk, with a word that stays long enough for its capture. Its rule breaks do not count
wire [15:0] sdq; wire [12:0] sA; wire [1:0] sBA; wire sL, sH, sCS, sWE, sRAS, sCAS, sCKE;
sdram_de10 ref_(.init(init), .clk(clk), .SDRAM_DQ(sdq), .SDRAM_A(sA), .SDRAM_DQML(sL), .SDRAM_DQMH(sH), .SDRAM_BA(sBA),
	.SDRAM_nCS(sCS), .SDRAM_nWE(sWE), .SDRAM_nRAS(sRAS), .SDRAM_nCAS(sCAS), .SDRAM_CKE(sCKE),
	.ch0_addr(dl ? ioa : a0), .ch0_rd(rd0 & ~dl), .ch0_wr(dl ? iow : wr0), .ch0_din(dl ? iod : d0), .ch0_dout(r0), .ch0_ready(srdy0),
	.ch1_addr(a1), .ch1_rd(rd1), .ch1_wr(wr1), .ch1_din(d1), .ch1_dout(r1), .ch1_ready(srdy1));
adam_sdram_model #(.T_AC(15000), .T_OH(14000), .T_IS(0), .T_IH(0), .STRICT_INIT(0), .REF_GAP(2000000000)) schip(.clk(~clk), .cs_n(sCS),
	.ras_n(sRAS), .cas_n(sCAS), .we_n(sWE), .ba(sBA), .a(sA), .dqm({sH, sL}), .dq(sdq));
integer apart = 0;
reg same_q = 0;                                      // the bytes are compared once a read has filled each cache
always @(posedge clk) begin
	#1;
	if (rdy0 !== srdy0 || rdy1 !== srdy1 || same_q && (q0 !== r0 || q1 !== r1)) begin
		apart = apart + 1;
		if (apart < 5) $display("APART ready %b%b, upstream %b%b, data %h %h, upstream %h %h, %0t ps", rdy0, rdy1, srdy0, srdy1, q0, q1, r0, r1, $time);
	end
end

// ---- the lane: a strobe every GAP + 2 clocks, held while ioctl_wait is high (sys/lw_lane.sv)
function [7:0] rom(input [24:0] a); rom = a[7:0] * 8'd7 + a[15:8] * 8'd13 + a[19:16] * 8'd29 + 8'h5a; endfunction
localparam [1:0] L_IDLE = 0, L_STB = 1, L_ACK = 2, L_NEXT = 3;
reg   [1:0] ps = L_IDLE;
reg   [2:0] cnt = 0;
reg         go = 0;
integer     sent = 0;
always @(posedge clk) begin
	case (ps)
		L_IDLE: begin strobe <= 0; if (go && sent < NDL) ps <= L_STB; end
		L_STB:  begin strobe <= 1; cnt <= 0; lane_d <= rom(sent); sent <= sent + 1; ps <= L_ACK; end
		L_ACK:  begin strobe <= 0; if (lwait) cnt <= 0; else if (cnt == GAP - 1) ps <= L_NEXT; else cnt <= cnt + 1'd1; end
		L_NEXT: ps <= sent < NDL ? L_STB : L_IDLE;
	endcase
	wr <= strobe;
	if (strobe) begin ioa <= ioa + 1'd1; iod <= lane_d; end
	iow <= wr;
end

// ---- the CPU. The request rises before edge 0; WAIT is sampled at edge 11 (and every 12 after), a data byte is taken 12 later,
// an opcode at 23 + 8 (de25/NOTES.md, "SDRAM")
reg [7:0] img0 [0:(1<<20)-1], img1 [0:(1<<21)-1];     // what the two halves hold
reg       has0 [0:(1<<20)-1], has1 [0:(1<<21)-1];
integer i, k, n = 0, bad = 0, waits = 0, late = 0, worst = 0, seed = SEED, r, c;
function rdy(input c); rdy = c ? rdy1 : rdy0; endfunction
task automatic rdcyc(input c, input [20:0] ad, input m1); reg [7:0] want, got; integer lat, s; begin
	want = c ? img1[ad] : img0[ad[19:0]];
	@(posedge clk); #1;
	if (c) begin a1 = {4'd2, ad}; rd1 = 1; end else begin a0 = {5'd0, ad[19:0]}; rd0 = 1; end
	lat = -1; s = m1 ? 23 : 11;
	for (k = 0; k <= s; k = k + 1) begin
		@(posedge clk);
		if (k > 0 && lat < 0 && rdy(c)) lat = k;
		if (k == s && !rdy(c)) begin s = s + 12; waits = waits + 1; end
	end
	repeat (m1 ? 8 : 12) @(posedge clk);
	got = c ? q1 : q0;
	n = n + 1;
	if (got !== want) begin bad = bad + 1; if (bad < 5) $display("READ ch%0d %h: %h, wanted %h, %0t ps", c, ad, got, want, $time); end
	if (lat > worst) worst = lat;
	#1; rd0 = 0; rd1 = 0;
	repeat (m1 ? 15 : 11) @(posedge clk);
end endtask
task automatic wrcyc(input c, input [20:0] ad, input [7:0] v, input integer low); begin
	@(posedge clk); #1;
	if (c) begin a1 = {4'd2, ad}; d1 = v; wr1 = 1; img1[ad] = v; has1[ad] = 1; end
	else   begin a0 = {5'd0, ad[19:0]}; d0 = v; wr0 = 1; img0[ad[19:0]] = v; has0[ad[19:0]] = 1; end
	repeat (12) @(posedge clk);
	while (!rdy(c)) @(posedge clk);
	#1; wr0 = 0; wr1 = 0;
	repeat (low) @(posedge clk);
end endtask

reg [20:0] pc, ad; reg [7:0] v; reg ch;
initial begin
	for (i = 0; i < (1 << 20); i = i + 1) has0[i] = 0;
	for (i = 0; i < (1 << 21); i = i + 1) has1[i] = 0;
	#(T * 20 + 3) init = 0;
	dl = 1; go = 1;                                   // the first byte is sent during the start-up
	wait (sent == NDL); repeat (60) @(posedge clk);
	r = chip.writes; dl = 0; go = 0;
	if (r != NDL) begin bad = bad + 1; $display("the download wrote %0d bytes of %0d", r, NDL); end
	for (i = 0; i < NDL; i = i + 1) begin img0[i] = rom(i); has0[i] = 1; end
	wrcyc(1, 21'd5, 8'h12, 11); rdcyc(1, 21'd5, 0);
	rdcyc(0, 21'd0, 0);
	same_q = 1;
	for (i = 1; i < NDL; i = i + 1) rdcyc(0, i, 0);
	pc = 0;
	for (i = 0; i < N; i = i + 1) begin
		r = $unsigned($random(seed)) % 16; ch = $unsigned($random(seed)) % 2; v = $random(seed);
		ad = ch ? $unsigned($random(seed)) % (1 << 21) : $unsigned($random(seed)) % (1 << 20);
		case (r)
			0, 1, 2: wrcyc(ch, ad, v, 11);
			3: begin wrcyc(ch, ad, v, 2); rdcyc(ch, ad, 0); end                        // written, and read straight back
			4: begin wrcyc(ch, ad, v, 11); rdcyc(ch, ad, 0); wrcyc(ch, ad ^ 1, ~v, 11); rdcyc(ch, ad ^ 1, 0); rdcyc(ch, ad, 0); end
			5, 6: begin while (!(ch ? has1[ad] : has0[ad[19:0]])) ad = ch ? ad + 1 : (ad + 1) % (1 << 20); rdcyc(ch, ad, 0); end
			default: begin pc = $unsigned($random(seed)) % 8 == 0 ? $unsigned($random(seed)) % NDL : (pc + 1) % NDL; rdcyc(0, pc, 1); end
		endcase
		if ($unsigned($random(seed)) % 64 == 0) repeat ($unsigned($random(seed)) % 1500) @(posedge clk);
	end
	if (bad == 0 && apart == 0 && chip.errors == 0 && clash == 0 && worst <= 14)
		$display("PASS P %0d DC %0d DI %0d GAP %0d: %0d reads, %0d wait states, worst ready at edge %0d, longest refresh gap %0d ns",
			P, DC, DI, GAP, n, waits, worst, chip.worst / 1000);
	else $display("FAIL P %0d DC %0d DI %0d GAP %0d: %0d bad, %0d clocks apart from upstream, chip %0d, clash %0d, worst edge %0d",
		P, DC, DI, GAP, bad, apart, chip.errors, clash, worst);
	$finish;
end
endmodule
