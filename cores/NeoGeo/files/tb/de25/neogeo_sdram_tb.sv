// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv behind rtl/mem/sdram_mux.sv on two strict chip models (neogeo_mem_models.sv): random 68000,
// sprite, fix, M1, refresh, ROM copy, CD writes and DMA, over all 128 MB, with the clock switch's quiesce at random.
`timescale 1ns/1ns
module tb;
reg clk = 0; always #5 clk = ~clk;
integer SEED = 1, N = 60000;
integer errors = 0;
integer first = 0;                     // clocks to the first command after init
function automatic [15:0] hsh(input [26:1] a); hsh = a[16:1] ^ {a[26:17], 6'h15} ^ {a[8:1], a[24:17]}; endfunction

// what the memory must hold
reg [15:0] ref_m [int unsigned];
function automatic [15:0] want(input [26:1] a); want = ref_m.exists({6'd0, a}) ? ref_m[{6'd0, a}] : hsh(a); endfunction

reg         nRESET = 0, cdx = 0, quiesce = 0, init = 1;
reg  [23:1] A = 0;
reg  [15:0] D = 0;
reg         nAS = 1, nLDS = 1, nUDS = 1, nROMOE = 1, nPORTOE = 1, nSROMOE = 1;
reg  [26:0] P2 = 0;
reg         PCK1 = 0, PCK2 = 0, RF = 0;
reg  [15:0] SL = 0;
reg  [26:0] CA = 0;
wire [15:0] PD, SR;
wire        PRDY;
wire [63:0] CR;
wire        wr, rd, one, rf, ready;
wire [26:1] sa;
wire [15:0] dout, din;
wire  [1:0] bs;
reg         dl_en = 0, dl_wr = 0;
reg  [15:0] dl_d = 0;
reg  [26:0] dl_a = 0;
reg         dma = 0;
reg  [23:0] dma_in = 0, dma_out = 0;
reg  [15:0] dma_d = 0;
wire        dma_busy;
reg   [2:0] area = 0;
reg         ext_wr = 0, ext_rd = 0;
reg   [1:0] bank = 0;
reg         use_spr = 0, use_fix = 0, rd_spr = 0, wr_spr = 0, wr_fix = 0;
reg         z_req = 0;
reg  [18:1] z_addr = 0;
wire        z_ack;
wire [63:0] z_data;
reg   [2:0] g = 0;
always @(posedge clk) g <= g + 1'd1;

sdram_mux MUX(.CLK(clk), .nRESET(nRESET), .nSYSTEM_G(1'b1), .SYSTEM_CDx(cdx), .M68K_ADDR(A[20:1]), .M68K_DATA(D), .nAS(nAS),
	.nLDS(nLDS), .nUDS(nUDS), .DATA_TYPE(1'b0), .nROMOE(nROMOE), .nPORTOE(nPORTOE), .nSROMOE(nSROMOE), .P2ROM_ADDR(P2),
	.PROM_DATA(PD), .PROM_DATA_READY(PRDY), .PCK2(PCK2), .S_LATCH(SL), .FIX_BANK(2'd0), .FIX_EN(1'b1), .SROM_DATA(SR),
	.PCK1(PCK1), .CROM_ADDR(CA), .SPR_EN(1'b1), .CR_DOUBLE(CR), .REFRESH_EN(RF), .SDRAM_WR(wr), .SDRAM_RD(rd),
	.SDRAM_ADDR(sa), .SDRAM_DOUT(dout), .SDRAM_DIN(din), .SDRAM_READY(ready), .SDRAM_BS(bs), .SDRAM_RFSH(rf),
	.SDRAM_ONE(one), .Z_GATE(g == 0), .Z_REQ(z_req), .Z_ADDR(z_addr), .Z_ACK(z_ack), .Z_DATA(z_data),
	.DL_EN(dl_en), .DL_DATA(dl_d), .DL_ADDR(dl_a), .DL_WR(dl_wr), .DMA_RUNNING(dma), .DMA_ADDR_IN(dma_in),
	.DMA_ADDR_OUT(dma_out), .DMA_DATA_OUT(dma_d), .DMA_SDRAM_BUSY(dma_busy), .CD_TR_AREA(area), .CD_EXT_WR(ext_wr),
	.CD_EXT_RD(ext_rd), .CD_BANK_SPR(bank), .CD_USE_SPR(use_spr), .CD_TR_RD_SPR(rd_spr), .CD_TR_WR_SPR(wr_spr),
	.CD_USE_FIX(use_fix), .CD_TR_RD_FIX(1'b0), .CD_TR_WR_FIX(wr_fix));

wire [12:0] SA;
wire  [1:0] SBA;
wire        nCS, nRAS, nCAS, nWE, QH, QL;
tri  [15:0] DQ;
reg  [26:1] cpa = 0;
reg         cpreq = 0;
wire        cprd, cpbusy, parked;
wire [15:0] cpd;
reg         cp_rst = 1, cp_w = 0;
reg  [63:0] cp_wd = 0;
cpram CP(.clock(clk), .reset(cp_rst), .wr(cp_w), .data(cp_wd), .rd(cprd), .q(cpd));
sdram S(.init(init), .clk(clk), .clk_ram(clk), .SDRAM_DQ(DQ), .SDRAM_A(SA), .SDRAM_DQML(QL), .SDRAM_DQMH(QH), .SDRAM_BA(SBA),
	.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(), .SDRAM_CLK(),
	.addr(sa), .dout(dout), .din(din), .wr(wr), .bs(bs), .rd(rd), .one(one), .ready(ready), .refresh(rf),
	.cpaddr(cpa), .cpdin(cpd), .cprd(cprd), .cpreq(cpreq), .cpbusy(cpbusy), .quiesce(quiesce), .parked(parked));
wire [15:0] q0, q1;
wire        oe0, oe1;
neogeo_chip #(.CHIP(0)) C0(.clk(clk), .cs_n(nCS),  .ras_n(nRAS), .cas_n(nCAS), .we_n(nWE), .ba(SBA), .a(SA), .dqm({QH, QL}), .d(DQ), .q(q0), .oe(oe0));
neogeo_chip #(.CHIP(1)) C1(.clk(clk), .cs_n(~nCS), .ras_n(nRAS), .cas_n(nCAS), .we_n(nWE), .ba(SBA), .a(SA), .dqm({QH, QL}), .d(DQ), .q(q1), .oe(oe1));
assign DQ = oe0 ? q0 : oe1 ? q1 : 16'hzzzz;

task bad(input string w, input [26:0] a, input [63:0] got, input [63:0] exp);
	errors = errors + 1;
	if (errors < 9) $display("FAIL %s at %h: got %h want %h, time %0t", w, a, got, exp, $time);
endtask

// the controller's own drive never meets a chip's; parked means no command, and no bank open or precharging
integer n_park = 0;
always @(posedge clk) begin
	if (S.dq_oe & (oe0 | oe1)) bad("two drivers on DQ", 0, 0, 0);
	if (parked) begin
		n_park = n_park + 1;
		if ({nRAS, nCAS, nWE} != 3'b111 || |C0.open || |C1.open) bad("parked with a bank open or a command", 0, {61'd0, nRAS, nCAS, nWE}, 7);
	end
end
// ... and every bank's precharge and both refreshes are over for a command on the next clock
always @(posedge clk) #1 if (parked) for (int b = 0; b < 4; b++)
	if (C0.t - C0.t_pre[b] < 1 || C1.t - C1.t_pre[b] < 1 || C0.t - C0.t_ref < 7 || C1.t - C1.t_ref < 7) bad("parked too early, bank", b, 0, 0);
integer rq = 0;
always @(posedge clk) begin
	rq <= $urandom_range(0, 3000);
	if (rq == 0 && ~init) quiesce <= 1; else if (parked && rq < 60) quiesce <= 0;
end

integer n68 = 0, nC = 0, nS = 0, nZ = 0, nW = 0, nD = 0, nCP = 0;

// ---- the LSPC's clients in its 64-clock slot, and the Z80's, each on its own; quiesce may hold them: then no check
function automatic [63:0] line4(input [26:0] a);
	line4 = {want({a[26:3], 2'd0}), want({a[26:3], 2'd1}), want({a[26:3], 2'd2}), want({a[26:3], 2'd3})};
endfunction
reg  [63:0] c_w;
reg  [15:0] s_w;
reg  [26:1] wa;
reg  [26:1] pw_a = 0;                                  // the CD write under way: a read beside it may see it or not
reg         pw = 0;
always @(posedge clk) if (ext_wr | wr_spr | wr_fix) begin pw <= 1; pw_a <= wa; end
reg         on = 0, c_v = 0, s_v = 0, held = 0;
reg  [26:0] c_a;
reg  [15:0] s_l;
wire [26:1] s_wa = cdx ? {8'b0_0000_100, s_l[15:4], s_l[2:0], ~s_l[3]} : {6'b0_0000_1, 2'b00, s_l[15:4], s_l[2:0], ~s_l[3]};
reg   [5:0] slot = 0;
reg   [7:0] line = 0;
integer     q_age = 0;
always @(posedge clk) q_age <= quiesce ? 0 : q_age + 1;
always @(posedge clk) if (on) begin
	slot <= slot + 1'd1;
	if (slot == 63) begin line <= line + 1'd1; RF <= (line > 200); end
	if (slot == 58) begin PCK1 <= 1; CA <= {$urandom} & 27'h7FFFFF8; end
	if (slot == 26) begin PCK2 <= 1; SL <= $urandom; end
	if (slot == 30) begin PCK2 <= 0; s_l <= SL; s_v <= ~RF & ~use_fix; end
	if (slot == 62) begin PCK1 <= 0; c_a <= CA; c_w <= line4(CA); c_v <= ~RF & ~use_spr; end
	if (slot == 31) s_w <= want(s_wa);
	if (slot == 50) begin                              // 52 clocks after the request
		if (c_v && q_age > 200) begin
			nC = nC + 1;
			if (CR !== c_w && CR !== line4(c_a) && !(pw && pw_a[26:3] == c_a[26:3]))
				bad("C", c_a, CR, c_w);
		end
		c_v <= 0;
	end
	if (slot == 20) begin                              // 54 clocks after
		if (s_v && q_age > 200) begin
			nS = nS + 1;
			if (SR !== s_w && SR !== want(s_wa) && !(pw && pw_a == s_wa)) bad("S", {s_wa, 1'b0}, {48'd0, SR}, {48'd0, want(s_wa)});
		end
		s_v <= 0;
	end
end
reg z_on = 0;
wire [63:0] z_want = {want({8'h02, z_addr[18:3], 2'd3}), want({8'h02, z_addr[18:3], 2'd2}), want({8'h02, z_addr[18:3], 2'd1}), want({8'h02, z_addr[18:3], 2'd0})};
initial forever begin
	@(posedge clk);
	if (on & z_on & ~cdx & nRESET) begin
		z_addr <= $urandom; z_req <= ~z_req; @(posedge clk);
		while (z_ack !== z_req) @(posedge clk);
		repeat (4) @(posedge clk);
		nZ = nZ + 1;
		if (z_data !== z_want) bad("M1", {8'h02, z_addr, 1'b0}, z_data, z_want);
		repeat ($urandom_range(0, 60)) @(posedge clk);
	end
end

// ---- the 68000 and the CD's DMA ----
task wait_rdy; while (~PRDY) @(posedge clk); endtask
reg [15:0] wv;
wire [26:1] wa_ram = {5'd0, ~A[20], A[20:1]};
wire [26:1] wa_spr = {3'b001, 1'b0, bank, A[19:7], A[5:2], ~A[6], ~A[1]};
wire [26:1] wa_fix = {8'b0_0000_100, A[17:6], A[3:1], ~A[5]};
task cpu_rd;
	integer k;
	k = cdx ? $urandom_range(0, 3) : $urandom_range(0, 2);
	A <= $urandom; P2 <= {$urandom} % 27'h7D00000; @(posedge clk); #1;
	case (k)
		0: wa = 26'h100000 + {7'd0, A[19:1]};
		1: wa = cdx ? {8'd0, A[18:1]} : {10'd0, A[16:1]};
		2: wa = cdx ? wa_ram : 26'h180000 + P2[26:1];
		default: wa = wa_spr;
	endcase
	nAS <= 0; nLDS <= 0; nUDS <= 0; area <= 0;
	nROMOE <= (k != 0); nSROMOE <= (k != 1); nPORTOE <= ~(k == 2 && ~cdx); ext_rd <= (k == 2 && cdx); rd_spr <= (k == 3);
	repeat (2) @(posedge clk);
	wait_rdy;
	n68 = n68 + 1;
	if (PD !== want(wa)) bad(k == 0 ? "P" : k == 1 ? "system" : k == 2 ? (cdx ? "work RAM" : "P2") : "sprite RAM", {wa, 1'b0}, {48'd0, PD}, {48'd0, want(wa)});
	nAS <= 1; nLDS <= 1; nUDS <= 1; nROMOE <= 1; nSROMOE <= 1; nPORTOE <= 1; ext_rd <= 0; rd_spr <= 0;
	repeat ($urandom_range(4, 12)) @(posedge clk);
endtask
task cpu_wr;                                               // CD: work RAM, sprites or fix, bytes and words
	integer k;
	reg l, u;
	k = $urandom_range(0, 2); A <= $urandom; D <= $urandom; l = $urandom; u = $urandom; if (l & u) l = 0;
	@(posedge clk); #1;
	wa = (k == 0) ? wa_ram : (k == 1) ? wa_spr : wa_fix;
	wv = want(wa);
	if (k == 2) begin if (A[4]) wv[15:8] = D[7:0]; else wv[7:0] = D[7:0]; end
	else begin if (~l) wv[7:0] = D[7:0]; if (~u) wv[15:8] = D[15:8]; end
	nAS <= 0; nLDS <= l; nUDS <= u; area <= (k == 2) ? 3'd5 : 3'd0;
	ext_wr <= (k == 0); wr_spr <= (k == 1); wr_fix <= (k == 2);
	repeat (24) @(posedge clk);                        // the DE10 gives a CPU write no answer: three 68000 clocks at least
	while (wr | ~ready | MUX.CD_TR_RUN | quiesce | q_age < 40) @(posedge clk);
	ref_m[{6'd0, wa}] = wv; nW = nW + 1;
	ext_wr <= 0; wr_spr <= 0; wr_fix <= 0; nAS <= 1; nLDS <= 1; nUDS <= 1;
	repeat ($urandom_range(4, 12)) @(posedge clk);
endtask
task dma_copy;                                             // DMA: read work RAM, write sprites; cd.sv looks at busy 20 clocks after it asks
	reg [15:0] v;
	dma <= 1; area <= 0; @(posedge clk);
	repeat (8) begin
		dma_in <= {$urandom} & 24'h1FFFFE; @(posedge clk); #1;
		wa = {5'd0, ~dma_in[20], dma_in[20:1]};
		ext_rd <= 1; repeat (20) @(posedge clk);
		while (dma_busy | quiesce | q_age < 40) @(posedge clk);
		@(posedge clk);
		if (PD !== want(wa)) bad("DMA read", {wa, 1'b0}, {48'd0, PD}, {48'd0, want(wa)});
		v = PD;
		ext_rd <= 0; dma_out <= {$urandom} & 24'h0FFFFE; dma_d <= v ^ 16'h5AA5; @(posedge clk); #1;
		wa = {3'b001, 1'b0, bank, dma_out[19:7], dma_out[5:2], ~dma_out[6], ~dma_out[1]};
		wr_spr <= 1; repeat (20) @(posedge clk);
		while (dma_busy | quiesce | q_age < 40) @(posedge clk);
		@(posedge clk);
		ref_m[{6'd0, wa}] = v ^ 16'h5AA5;
		wr_spr <= 0; nD = nD + 1; repeat (2) @(posedge clk);
	end
	dma <= 0; @(posedge clk);
endtask
task rom_copy;                                             // 1 KB through the copy port, in reset, refreshes running
	integer i;
	reg [63:0] v;
	cp_rst <= 0; cpa <= {$urandom} & 26'h3FFFE00; @(posedge clk); #1;
	for (i = 0; i < 128; i = i + 1) begin
		v = {$urandom, $urandom}; cp_wd <= v; cp_w <= 1; @(posedge clk);
		ref_m[{6'd0, cpa} + i*4]     = v[15:0];  ref_m[{6'd0, cpa} + i*4 + 1] = v[31:16];
		ref_m[{6'd0, cpa} + i*4 + 2] = v[47:32]; ref_m[{6'd0, cpa} + i*4 + 3] = v[63:48];
		if ($urandom_range(0, 3) == 0) begin cp_w <= 0; @(posedge clk); end
	end
	cp_w <= 0; repeat (3) @(posedge clk);
	cpreq <= 1; @(posedge clk); while (~cpbusy) @(posedge clk);
	cpreq <= 0; while (cpbusy) @(posedge clk);
	cp_rst <= 1; @(posedge clk);
	nCP = nCP + 1;
endtask

integer    i, j;
reg [26:1] last_cp [0:63];
initial begin
	void'($value$plusargs("seed=%d", SEED)); void'($value$plusargs("n=%d", N)); i = $urandom(SEED);
	for (i = 0; i < (1 << 25); i = i + 1) begin            // {column 9, bank, row, column 8:0} is the address
		C0.mem[{i[23:22], i[21:9], i[24], i[8:0]}] = hsh({1'b0, i[24:0]});
		C1.mem[{i[23:22], i[21:9], i[24], i[8:0]}] = hsh({1'b1, i[24:0]});
	end
	repeat (50) @(posedge clk);
	init <= 0; i = 0;
	while (~ready) begin @(posedge clk); i = i + 1; end
	if (first < 19334 || C0.n_ref < 8 || C1.n_ref < 8 || ~C0.mode_ok | ~C1.mode_ok) begin errors++; $display("FAIL start-up: first command at clock %0d (200 us are 19334)", first); end
	$display("start-up: %0d clocks to ready, %0d and %0d refreshes, mode registers %s", i, C0.n_ref, C1.n_ref, (C0.mode_ok & C1.mode_ok) ? "set" : "NOT SET");
	if (i < 19300 || !C0.mode_ok || !C1.mode_ok) errors = errors + 1;
	for (j = 0; j < 64; j = j + 1) begin rom_copy; last_cp[j] = cpa; end
	dl_en <= 1;                                            // a direct download, a word at a time
	for (j = 0; j < 400; j = j + 1) begin
		dl_a <= {$urandom} & 27'h7FFFFFE; dl_d <= $urandom; dl_wr <= 1; @(posedge clk); dl_wr <= 0;
		@(posedge clk); while (wr) @(posedge clk);
		ref_m[{6'd0, dl_a[26:1]}] = dl_d;
	end
	dl_en <= 0; repeat (20) @(posedge clk);
	nRESET <= 1; on <= 1; z_on <= 1; repeat (20) @(posedge clk);
	for (j = 0; j < 64; j = j + 1) if (last_cp[j] >= 26'h180000 && last_cp[j] < 26'h3FFFE00) repeat (8) begin   // copied blocks, through P2
		P2 <= {last_cp[j], 1'b0} + 2 * $urandom_range(0, 511) - 27'h300000; @(posedge clk); #1;
		wa = 26'h180000 + P2[26:1]; nAS <= 0; nPORTOE <= 0; repeat (2) @(posedge clk); wait_rdy;
		if (PD !== want(wa)) bad("copied word", {wa, 1'b0}, {48'd0, PD}, {48'd0, want(wa)});
		nAS <= 1; nPORTOE <= 1; repeat (8) @(posedge clk);
	end
	for (j = 0; j < N; j = j + 1) cpu_rd;
	z_on <= 0; repeat (200) @(posedge clk);
	on <= 0; repeat (200) @(posedge clk); cdx <= 1; repeat (20) @(posedge clk); s_v = 0; c_v = 0; slot = 0; on <= 1;   // no read across the change
	for (j = 0; j < N; j = j + 1) begin
		if (j % 500 == 0) begin use_spr <= $urandom; use_fix <= $urandom; bank <= $urandom; repeat (200) @(posedge clk); end
		case ($urandom_range(0, 15)) 0: dma_copy; 1, 2, 3, 4, 5, 6: cpu_wr; default: cpu_rd; endcase
	end
	repeat (100) @(posedge clk);
	errors = errors + C0.errs + C1.errs;
	$display("chip 0: %0d activates %0d reads %0d writes %0d refreshes, %0d rule breaks (tRCD %0d tRP %0d tRAS %0d tRC %0d tRFC %0d tWR %0d bank %0d ref %0d mode %0d)",
		C0.n_act, C0.n_rd, C0.n_wr, C0.n_ref, C0.errs, C0.e_rcd, C0.e_rp, C0.e_ras, C0.e_rc, C0.e_rfc, C0.e_wr, C0.e_bank, C0.e_ref, C0.e_mode);
	$display("chip 1: %0d activates %0d reads %0d writes %0d refreshes, %0d rule breaks (tRCD %0d tRP %0d tRAS %0d tRC %0d tRFC %0d tWR %0d bank %0d ref %0d mode %0d)",
		C1.n_act, C1.n_rd, C1.n_wr, C1.n_ref, C1.errs, C1.e_rcd, C1.e_rp, C1.e_ras, C1.e_rc, C1.e_rfc, C1.e_wr, C1.e_bank, C1.e_ref, C1.e_mode);
	$display("checked: 68000 %0d, C %0d, S %0d, M1 %0d, CD writes %0d, DMA %0d, copies %0d; parked %0d clocks", n68, nC, nS, nZ, nW, nD, nCP, n_park);
	if (n_park < 100 || nC < 100 || nZ < 100 || nD < 100) begin errors = errors + 1; $display("FAIL too little traffic"); end
	$display("%s neogeo_sdram: %0d errors", errors != 0 ? "FAIL" : "PASS", errors);
	$finish;
end
always @(posedge clk) if (~init && !ready && !C0.n_ref && !C1.n_ref && {nRAS, nCAS, nWE} == 3'b111) first <= first + 1;
initial begin #2000000000; $display("FAIL neogeo_sdram: timeout"); $finish; end
endmodule
