// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core (emu) with the framework's own hps_io, mailbox master, walker, player and link front, wired as
// sys_top_de25.sv wires them, on an on-chip RAM model. A host by Main's rules for C_CAPS bit 14 serves the disks: what goes to
// the controllers as ring 1 records, the poll and every read on the link. Main itself was not run. de25/DISK-LANE.md has the rules
// and the guesses. The guest is pcxtega_disk.S. "L" lines are the guest's view and the controllers', the same on either carrier.
// plusargs: MODE=lane|old|link (old: a session, the disks on the link; link: no session), MENU (hex, status), WORDCLK (50 MHz clocks
// a link word), ROUND (clocks between two polls), OCLAT (100 MHz clocks an access of the RAM takes), QUIET (no menu or picture messages),
// CUT=ADDRESS NTH WORD (io_wait held from that word of the nth record to that address on; hex, decimal, decimal, with dots between),
// AFTER=repair (else the core starts again), RST= the same form (the machine's reset there), LOADACT (a file, in two parts, behind that
// data record), STACK (1: a block's records and its task file in ring 1 together; 2: the task file only after they have played),
// DEEP (at most so many data records), INWORD (1, 2, 3: a link message between two sectors),
// RACE (2, 3: the closing task file waits for the guest's reset or second command, before or behind the look; 4: the read of the
// registers behind the poll does; 5: the second file of a reset's answer does; 6: the host starts afresh with a command taken), LOOK (the request read
// again before it), TRACE, PAUSEOP (F12 and a file at that operation), FLT (a planted fault), MS (the limit), ACKWAIT (ms the card takes for a write)
`timescale 1ns/1ps
module pcxtega_disk_tb;
reg c50 = 0, c100 = 0, c28 = 0, c57 = 0, csd = 0, c25 = 0, lock = 0, clk = 0;
initial forever begin c100 = 1; c50 = 1; #5 c100 = 0; #5 c100 = 1; c50 = 0; #5 c100 = 0; #5; end
initial begin #16.016; forever begin csd = 1; #10 csd = 0; #10; end end
initial begin #3.1; forever begin c57 = 1; c28 = 1; #8.73 c57 = 0; #8.73 c57 = 1; c28 = 0; #8.73 c57 = 0; #8.73; end end
initial forever #19.84 c25 = ~c25;
initial begin #2.3; forever #5 clk = ~clk; end
initial begin #1000 @(negedge c50) lock = 1; end
int flt = 0;
int stack = 0, race = 0, look = 0; bit nodrain = 0, trace = 0;
string mode = "lane", after = "";
bit quiet = 0;
int wordclk = 40, rnd = 200, oclat = 20, ms = 1500;
int loadact = 0, pauseop = 0; string at = "";
int cuts [3] = '{0, 0, 0}, rsts [3] = '{0, 0, 0}, nth [65536];      // address, nth, word; records so far to each address
logic [63:0] menu = 64'h60080;
int errors = 0;
function automatic void fail(input string s);
	errors++; if (errors <= 10) $display("FAIL %s at %0t us", s, $time / 1000);
endfunction

////////  the core
wire [383:0] hb;
wire sclk, ncs, nras, ncas, nwe, dqml, dqmh; wire [15:0] dq; wire [12:0] sa; wire [1:0] sba;
reg rst = 1, hwreset = 0;
initial #500 rst = 0;
emu emu (.CLK_50M(c50), .RESET(rst), .HPS_BUS(hb), .SDRAM_CLK(sclk), .SDRAM_A(sa), .SDRAM_BA(sba),
	.SDRAM_DQ(dq), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh), .SDRAM_nCS(ncs), .SDRAM_nCAS(ncas), .SDRAM_nRAS(nras),
	.SDRAM_nWE(nwe), .UART_CTS(1'b1), .UART_RXD(1'b1), .UART_DSR(1'b1), .SD_MISO(1'b1), .SD_CD(1'b1), .USER_IN(7'h7F));
sdram_chip chip (.clk(sclk), .cs(ncs), .ras(nras), .cas(ncas), .we(nwe), .a(sa), .ba(sba), .dqm({dqmh, dqml}), .dq(dq));

////////  the mailbox, as sys_top_de25.sv has it
`include "sys/ocram_cfg.vh"
reg  [31:0] gpo = 32'h8000_0000;
reg         hrst_n = 0;
wire [31:0] awaddr, wdata, araddr;
wire        awvalid, wvalid, bready, arvalid, rready;
reg         awready = 0, bvalid = 0, arready = 0, rvalid = 0;
reg  [31:0] rdata = 0;
wire        c0_req, c0_we, c0_grant, c0_done, c0_ok, s_hello, s_live, s_tick, osd_bind, c0_rest, c0_fault, c0_mid, c0_open;
wire [15:0] c0_off, f_tail, osd_rows, osd_deepest;
wire [31:0] c0_wdata, c0_rdata, rq_lba, m_lba, m_wd;
wire  [2:0] sec_ask, c0_sbind;
wire        evt_stop, c0_sfault, c0_smid, c0_wide, rq_post, rq_start, c0_ffault, c0_fmid, c0_mfault, c0_mmid;
wire        m_post, m_write, m_wv, m_start, m_wtake, m_pub;
wire  [7:0] m_arg;
wire [10:0] m_len;
hps_ocram_master #(.SEC_SLOT(OCRAM_SEC_SLOT), .SEC_FRAME(OCRAM_SEC_FRAME), .SEC_GAP(OCRAM_SEC_GAP),
                   .SEC_BLKSZ(OCRAM_BLKSZ), .FIO_RING(OCRAM_FIO_RING), .FIO_GAP(OCRAM_FIO_GAP), .FIO_SELS(OCRAM_FIO_SELS),
                   .MNT0_SLOT(OCRAM_MNT0_SLOT), .MNT1_SLOT(OCRAM_MNT1_SLOT), .MNT_FRAME(OCRAM_MNT_FRAME)) mst
(
	.clk(clk), .hps_rst_n(hrst_n), .gp_out(gpo), .present(), .line(),
	.c0_req(c0_req), .c0_we(c0_we), .c0_off(c0_off), .c0_wdata(c0_wdata), .c0_grant(c0_grant), .c0_done(c0_done),
	.c0_ok(c0_ok), .c0_rdata(c0_rdata), .s_hello(s_hello), .s_live(s_live), .s_tick(s_tick), .osd_bind(osd_bind),
	.c0_rest(c0_rest), .c0_fault(c0_fault), .c0_mid(c0_mid), .c0_open(c0_open), .osd_rows(osd_rows), .osd_deepest(osd_deepest),
	.sec_ask(sec_ask), .evt_stop(evt_stop), .c0_sfault(c0_sfault), .c0_smid(c0_smid), .c0_sbind(c0_sbind),
	.c0_wide(c0_wide), .rq_post(rq_post), .rq_lba(rq_lba), .rq_start(rq_start), .c0_mfault(c0_mfault), .c0_mmid(c0_mmid),
	.m_post(m_post), .m_write(m_write), .m_arg(m_arg), .m_len(m_len), .m_lba(m_lba), .m_wv(m_wv), .m_wd(m_wd),
	.m_start(m_start), .m_wtake(m_wtake), .m_pub(m_pub), .f_tail(f_tail), .c0_ffault(c0_ffault), .c0_fmid(c0_fmid),
	.mark_line(), .e_ask(), .e_v(1'b0), .e_d(42'd0), .e_free(), .p_post(1'b0), .p_arg(8'd0), .p_n(11'd0),
	.p_wv(1'b0), .p_wd(32'd0), .p_start(), .p_wtake(),
	.awid(), .awaddr(awaddr), .awlen(), .awsize(), .awburst(), .awlock(), .awcache(), .awprot(), .awuser(),
	.awvalid(awvalid), .awready(awready), .wid(), .wdata(wdata), .wstrb(), .wlast(), .wvalid(wvalid), .wready(awready),
	.bid(8'd0), .bresp(2'd0), .bvalid(bvalid), .bready(bready), .arid(), .araddr(araddr), .arlen(), .arsize(),
	.arburst(), .arlock(), .arcache(), .arprot(), .aruser(), .arvalid(arvalid), .arready(arready), .rid(8'd0),
	.rdata(rdata), .rresp(2'd0), .rlast(1'b1), .rvalid(rvalid), .rready(rready)
);
reg  [3:0]  lk_sel = 0;
reg         lk_clk = 0, stuck = 0;
reg  [15:0] lk_din = 0;
wire        p_own, p_hold, p_strobe, m_strobe, m_ack;
wire  [3:0] p_sel, m_sel;
wire [15:0] p_din, m_din;
wire        l_wait = hb[37] | stuck;     // stuck stands for whatever holds io_wait or vs_wait
hps_ocram_rx #(.ROWS(OCRAM_OSD_ROWS), .OSD_EN(OCRAM_OSD_EN), .SEC_EN(OCRAM_SEC_EN), .FRAME(OCRAM_SEC_FRAME),
               .GAP(OCRAM_SEC_GAP), .FIO_EN(OCRAM_FIO_EN), .FIO_RING(OCRAM_FIO_RING), .FIO_GAP(OCRAM_FIO_GAP),
               .MNT_EN(OCRAM_MNT_EN), .MFRAME(OCRAM_MNT_FRAME), .BLKSZ(OCRAM_BLKSZ), .FIO_SELS(OCRAM_FIO_SELS)) rx
(
	.clk(clk), .clk_sys(c50), .gp_out25(gpo[25]), .s_hello(s_hello), .s_live(s_live), .s_tick(s_tick),
	.bind_en(osd_bind), .sec_ask(sec_ask), .evt_stop(evt_stop), .c_rest(c0_rest), .c_fault(c0_fault), .c_mid(c0_mid),
	.c_open(c0_open), .c_sfault(c0_sfault), .c_smid(c0_smid), .c_sbind(c0_sbind), .c_wide(c0_wide), .rq_post(rq_post),
	.rq_lba(rq_lba), .rq_start(rq_start), .osd_rows(osd_rows), .osd_deepest(osd_deepest), .f_tail(f_tail), .c_ffault(c0_ffault),
	.c_fmid(c0_fmid), .c_mfault(c0_mfault), .c_mmid(c0_mmid), .m_post(m_post), .m_write(m_write), .m_arg(m_arg),
	.m_len(m_len), .m_lba(m_lba), .m_wv(m_wv), .m_wd(m_wd), .m_start(m_start), .m_wtake(m_wtake), .m_pub(m_pub),
	.p_post(), .p_arg(), .p_n(), .p_wv(), .p_wd(), .e_free(16'd0), .p_start(1'b0), .p_wtake(1'b0), .l_dout(16'd0),
	.c_req(c0_req), .c_we(c0_we), .c_off(c0_off), .c_wdata(c0_wdata),
	.c_grant(c0_grant), .c_done(c0_done), .c_ok(c0_ok), .c_rdata(c0_rdata), .sel(2'd0), .view(gpo[31]), .we(), .addr(),
	.dbyte(), .x_reset(1'b0), .x_hps_ack(1'b0), .x_req(1'b0), .x_lba(32'd0), .x_commit(1'b0), .x_wide(1'b1), .x_en(),
	.x_ack(), .x_wr(), .x_dat(), .x_adr(), .xm_hps_ack(2'd0), .xm_rd(2'd0), .xm_wr(2'd0), .xm_lba(64'd0), .xm_cnt(12'd0),
	.xm_en(), .xm_ack(), .l_busy(|lk_sel | ~gpo[31]), .l_wait(l_wait), .l_own(p_own), .l_hold(p_hold), .l_sel(p_sel),
	.l_strobe(p_strobe), .l_din(p_din)
);
lw_link link (.clk_sys(c50), .l_sel(lk_sel), .l_clk(lk_clk), .l_din(lk_din), .l_wait(l_wait),
	.p_own(p_own), .p_hold(p_hold), .p_sel(p_sel), .p_strobe(p_strobe), .p_din(p_din),
	.io_sel(m_sel), .io_strobe(m_strobe), .io_din(m_din), .io_ack(m_ack));
assign hb[31:16] = m_din;
assign hb[35:33] = {m_sel[1:0], m_strobe};
assign hb[45:38] = 8'd0;
assign hb[94:46] = 49'd0;
assign hb[204:203] = 2'd0;
assign hb[169:168] = 2'd0;
assign hb[382] = 1'b0;

// the on-chip RAM, one access at a time
logic [31:0] mem [16384];
int as = 0, ac = 0; logic [13:0] ao; logic [31:0] ad;
initial begin for (int i = 0; i < 16384; i++) mem[i] = 0; for (int i = 0; i < 65536; i++) nth[i] = 0; end
always @(posedge clk) begin
	awready <= 0; arready <= 0;
	case (as)
	0: if (arvalid) begin arready <= 1; ao <= araddr[15:2]; ac <= oclat; as <= 1; end
		else if (awvalid && wvalid) begin awready <= 1; ao <= awaddr[15:2]; ad <= wdata; ac <= oclat; as <= 2; end
	1: if (rvalid) begin if (rready) begin rvalid <= 0; as <= 0; end end
		else if (ac > 0) ac <= ac - 1;
		else begin rvalid <= 1; rdata <= mem[ao]; end
	default: if (bvalid) begin if (bready) begin bvalid <= 0; as <= 0; end end
		else if (ac > 0) ac <= ac - 1;
		else begin bvalid <= 1; mem[ao] = ad; end
	endcase
end

////////  what the decoders see: every word of every message, once and in the order the host sent it
logic [17:0] q0 [$], q2 [$], q3 [$];   // {last, first, word} of selects 0 (UIO), 2 and 3 (the menu)
bit resync = 0;                       // after a cut the rest of its message never comes
int strobes = 0, addr = 0; bit diskact = 0;
int seen0 = 0, seen2 = 0, seen3 = 0;
task automatic saw(input int s, input logic [15:0] w, input bit first);
	logic [17:0] e;
	case (s) 0: begin if (q0.size() == 0) begin fail("a UIO word nobody sent"); return; end e = q0.pop_front(); seen0++; end
	2: begin if (q2.size() == 0) begin fail("a menu word nobody sent"); return; end e = q2.pop_front(); seen2++; end
	default: begin if (q3.size() == 0) begin fail("a menu word nobody sent"); return; end e = q3.pop_front(); seen3++; end endcase
	if (e[16:0] != {first, w}) fail($sformatf("select %0d: word %h (first %0d), sent %h (first %0d)", s, w, first, e[15:0], e[16]));
endtask
always @(posedge c50) begin
	if (m_sel == 0) strobes = 0;
	if (m_strobe) begin
		if (strobes == 0) begin diskact = p_own && m_sel[0] && m_din == 16'h0061 && q0.size() > 1; if (diskact) begin addr = int'(q0[1][15:0]); nth[addr]++; end end
		if (m_sel[0]) saw(0, m_din, strobes == 0);
		if (m_sel[2]) saw(2, m_din, strobes == 0);
		if (m_sel[3]) saw(3, m_din, strobes == 0);
		strobes++;
		if (diskact && addr == cuts[0] && nth[addr] == cuts[1] && strobes == cuts[2]) begin stuck <= 1; $display("  io_wait held at word %0d of record %0d to %h", strobes, nth[addr], addr[15:0]); end
		if (diskact && addr == rsts[0] && nth[addr] == rsts[1] && strobes == rsts[2]) begin hwreset <= 1; $display("  reset at word %0d of record %0d to %h, %0d ring words standing", strobes, nth[addr], addr[15:0], standing()); end
	end
end
always @(posedge hwreset) begin repeat (200) @(posedge c50); hwreset <= 0; end

////////  the host: carriers
localparam int H_IDX1 = 5, C_HELLO = 32, C_CAPS = 34, C_IDX1 = 37, C_RING1 = 45, C_K9 = 61;
bit sess = 0, ide_lane = 0, dead = 0;
int fh = 0, n_data = 0, n_ring = 0, n_link = 0, nonce = 1, deepest = 0, t_play = 0;
logic [15:0] tx [300], rxw [300];
function automatic int standing(); standing = (fh - int'(mem[C_IDX1][15:0])) & 16'hFFFF; endfunction
task automatic drained(); room(0); endtask   // before every link word, without STACK before every record
task automatic placed(input int n); room(nodrain ? (n + 1) / 2 + 1 : 0); endtask
task automatic room(input int need);   // 0: all has played; else until so many words are free
	automatic int t = 0;
	if (!sess) return;
	while (need == 0 ? standing() != 0 : 1024 - standing() < need) begin
		@(posedge c50); t++;
		if (t > 1_000_000) begin             // 20 ms: the session ends, and the frames in the ring with it
			$display("  a record did not play for 20 ms: the session ends (%0d records on ring 1 so far)", n_ring);
			gpo = 32'h8000_0000; sess = 0; ide_lane = 0; dead = 1;
			repeat (2000) @(posedge c50); stuck <= 0;
			t = 0; while (mem[C_HELLO] != 32'h5154_0000 && t < 100000) begin @(posedge c50); t++; end
			if (t >= 100000) fail("the master does not stop");
			t = 0; while ((p_own || p_hold) && t < 100000) begin @(posedge c50); t++; end
			if (p_own || p_hold) fail("the player keeps the link");
			q0.delete(); q2.delete(); q3.delete();
			return;
		end
	end
	if (t > t_play) t_play = t;
endtask
task automatic lword(input logic [15:0] w, output logic [15:0] r);
	automatic int t = 0;
	@(negedge c50); lk_din = w; lk_clk = 1;
	while (!m_ack) begin @(negedge c50); t++; if (t > 1_000_000) begin $display("FAIL a link word is not acknowledged for 20 ms: the link hangs"); summary(); end end
	r = hb[15:0]; lk_clk = 0;
	while (m_ack) begin @(negedge c50); t++; end
	while (t < wordclk) begin @(negedge c50); t++; end
endtask
task automatic lmsg(input logic [3:0] sel, input int n);     // tx[0..n-1] on the link, replies in rxw
	@(negedge c50); lk_sel = sel; repeat (3) @(negedge c50);
	for (int i = 0; i < n; i++) begin
		if (sel[0]) q0.push_back({i == n-1, i == 0, tx[i]});
		if (sel[2]) q2.push_back({i == n-1, i == 0, tx[i]});
		if (sel[3]) q3.push_back({i == n-1, i == 0, tx[i]});
		lword(tx[i], rxw[i]);
	end
	@(negedge c50); lk_sel = 0; repeat (6) @(negedge c50);
endtask
task automatic rmsg(input int sel, input int n);             // tx[0..n-1] as one record of ring 1
	automatic int len = (n + 1) / 2, d;
	mem['h400 + (fh & 1023)] = {8'h30, n[0], 5'd0, sel[1:0], len[15:0]};
	for (int i = 0; i < len; i++) mem['h400 + ((fh + 1 + i) & 1023)] = {(2*i + 1 < n) ? tx[2*i + 1] : 16'd0, tx[2*i]};
	for (int i = 0; i < n; i++) case (sel)
		0: q0.push_back({i == n-1, i == 0, tx[i]});
		2: q2.push_back({i == n-1, i == 0, tx[i]});
		default: q3.push_back({i == n-1, i == 0, tx[i]});
	endcase
	fh += len + 1; mem[H_IDX1] = {16'd0, fh[15:0]};
	d = (fh - int'(mem[C_IDX1][15:0])) & 16'hFFFF; if (d > deepest) deepest = d;
endtask
task automatic msg(input int sel, input int n);              // a write-only message of any kind
	placed(n); if (dead) return;
	if (sess) rmsg(sel, n); else lmsg(4'b0001 << sel, n);
endtask
task automatic read_at(input logic [15:0] a, input int n);   // the link's: n words to rxw[3...]
	if (flt != 20) drained(); if (dead) return;
	tx[0] = 16'h0062; tx[1] = a; for (int i = 2; i < n + 3; i++) tx[i] = 0; lmsg(1, n + 3);
endtask
task automatic write_at(input logic [15:0] a, input int n);  // the n words are in tx[3...]
	placed(n + 3); if (dead) return;
	tx[0] = 16'h0061; tx[1] = a; tx[2] = 0;
	if (ide_lane) begin rmsg(0, n + 3); n_ring++; end else begin lmsg(1, n + 3); n_link++; end
	if (a == 16'hF0FF) begin n_data++; acted(); end
endtask
logic [31:0] lfsr = 32'h1234567;
function automatic logic [15:0] rand16(); lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]} * 32'd69069 + 1; rand16 = lfsr[31:16]; endfunction
task automatic set_status(input bit r);
	tx[0] = 16'h001E; for (int i = 0; i < 8; i++) tx[1 + i] = i < 4 ? menu[16*i +: 16] : 16'd0; tx[1][0] = r; msg(0, 9);
endtask
int shows = 0;
task automatic show();                 // a menu row on both outputs, a picture message, the status again
	if (quiet) return;
	case (shows++ % 4)
	0: begin tx[0] = 16'h0020 | 16'(shows % 16); for (int i = 1; i < 130; i++) tx[i] = rand16(); msg(2, 130); end
	1: begin tx[0] = 16'h0020 | 16'(shows % 16); for (int i = 1; i < 130; i++) tx[i] = rand16(); msg(3, 130); end
	2: begin tx[0] = 16'h0020; for (int i = 1; i < 12; i++) tx[i] = rand16(); msg(0, 12); end
	default: set_status(0);
	endcase
endtask
task automatic hello();
	gpo = 32'h8000_0000; repeat (400) @(posedge clk);
	for (int i = 0; i < 64; i++) mem[i] = 0;
	fh = 0; nonce++; gpo = 32'h9000_0000;
	for (int i = 0; i < 200000 && mem[C_HELLO] != 32'h4F43_0000; i++) @(posedge clk);
	mem[0] = {16'h4F43, nonce[15:0]};
	for (int i = 0; i < 200000 && mem[C_HELLO] != {16'h4F43, nonce[15:0]}; i++) @(posedge clk);
	if (mem[C_HELLO] != {16'h4F43, nonce[15:0]}) begin fail("no session"); return; end
	if (mem[C_RING1] != 32'h2968_0400) fail($sformatf("C_RING[1] %h", mem[C_RING1]));
	if (mem[C_K9] != 32'h000D_0004) fail($sformatf("C_K[9] %h: selects 0, 2, 3 and gap 4", mem[C_K9]));
	sess = 1; ide_lane = mode == "lane" && mem[C_CAPS][14] && mem[C_CAPS][1] && mem[C_K9][16];
	$display("  session: C_CAPS %h, C_K[9] %h: the disks over the %s", mem[C_CAPS], mem[C_K9], ide_lane ? "ring" : "link");
endtask

////////  files, always on the link: mask 13 has no select 1
logic [15:0] fw [256];
int filepart = 0;
task automatic fmsg(input int n);
	drained(); if (dead) return; @(negedge c50); lk_sel = 4'b0010; repeat (3) @(negedge c50);
	for (int i = 0; i < n; i++) lword(tx[i], rxw[i]);
	@(negedge c50); lk_sel = 0; repeat (6) @(negedge c50);
endtask
task automatic file_open(input logic [15:0] index, input logic [15:0] at);
	tx[0] = 16'h0055; tx[1] = index; fmsg(2);
	tx[0] = 16'h0053; tx[1] = 16'h00FF; tx[2] = at; tx[3] = 0; fmsg(4);
endtask
task automatic file_close(); tx[0] = 16'h0053; tx[1] = 0; fmsg(2); endtask
task automatic file_part(input int from); tx[0] = 16'h0054; for (int i = 0; i < 128; i++) tx[1 + i] = fw[from + i]; fmsg(129); endtask
function automatic logic [15:0] fsum();
	fsum = 0; for (int i = 0; i < 256; i++) fsum = {fsum[14:0], fsum[15]} + fw[i];
endfunction
task automatic acted();                // LOADACT: the file's two parts between the acts of one block
	automatic logic [15:0] keep [300];
	if (filepart == 0 && loadact != 0 && n_data == loadact) begin
		keep = tx; filepart = 1; file_open(2, 0); file_part(0); tx = keep; end
	else if (filepart == 1) begin keep = tx; filepart = 2; file_part(128); file_close(); tx = keep; $display("  a file loaded between two acts"); end
endtask
task automatic key(input logic [7:0] b); tx[0] = 16'h0005; tx[1] = {8'd0, b}; drained(); lmsg(1, 2); repeat (150000) @(posedge c50); endtask

////////  the disks
logic [15:0] hd [65536], fd [184320], rf [6], sreg [6];
int st = 0, left = 0, blk = 1, mult = 1, frm = 0; logic [31:0] lba = 0;
bit busy_cmd = 0;
logic [2:0] served = 0; int nrst = 0;  // the drive's resets the host has served
int nev = 0; bit held = 0;             // the guest's commands and resets in this operation
task automatic hold(input logic [7:0] status);
	automatic int t = 0;
	if (held || opk < 6 || opk > 10 || nev == 0 || (opk == 9 && status != 8'h54)) return;
	held = 1; while (nev < 2 && t < 5_000_000) begin @(posedge c50); t++; end
	if (nev < 2) fail("RACE: the guest did nothing"); repeat (100) @(posedge c50);
endtask
int rat = 5; bit rseen = 0;            // RACE 8: the answer waits until the guest has written register AT of its second command
task automatic behind();
	automatic int t = 0;
	if (held || opk < 11 || nev != 1) return;
	held = 1; while (!rseen && nev < 2 && t < 5_000_000) begin @(posedge c50); t++; end
	if (!rseen || nev > 1) fail("RACE: the answer did not come before the command");
endtask
task automatic regs(input logic [7:0] status, input logic [7:0] err);
	automatic logic [31:0] a = lba == 0 ? 0 : lba - 1;
	automatic bit newer = 0;
	sreg[0] = {err, 8'(blk)}; sreg[1] = {a[7:0], 8'(left)}; sreg[2] = a[23:8]; sreg[3] = 0; sreg[4] = 0;
	sreg[5] = {status, 4'hE, a[27:24]};
	if (stack != 1) nodrain = 0;
	if (race == 2) hold(status);
	if (race == 8) behind();
	if (look != 0) begin
		drained(); if (dead) return; tx[0] = 16'h0063; lmsg(1, 1); newer = rxw[0][2:0] != served;
		if (!newer && served == 4) begin read_at(16'hF000, 6); if (dead) return; for (int i = 0; i < 6; i++) if (i != 0 && rxw[3 + i] != rf[i]) newer = 1; end
		if (newer) begin st = 0; $display("  the look finds a newer request: no task file"); return; end
	end
	if (race == 3) hold(status);
	for (int i = 0; i < 6; i++) tx[3 + i] = sreg[i]; write_at(16'hF000, 6); nodrain = 0;
	if (flt != 20) drained();             // so that a cut is known here
	if (dead && after == "repair") begin
		// the task file did not reach its last word if the old request still stands: written again from the host's own copy
		dead = 0; tx[0] = 16'h0063; lmsg(1, 1);
		if (rxw[0][2:0] != 0) begin for (int i = 0; i < 6; i++) tx[3 + i] = sreg[i]; write_at(16'hF000, 6); end
	end
endtask
int deep = 0;                          // DEEP: at most so many data records stand on the ring
int inword = 0, nin = 0;               // INWORD: a mouse word on the link behind sectors 3 and 9; 1 the ring drained, 2 not, 3 a read of F000 (a fault)
task automatic between();
	automatic bit nd = nodrain;
	if (inword != 2) drained(); if (dead) return; nin++;
	if (inword == 3) begin read_at(16'hF000, 1); return; end
	tx[0] = 16'h0004; tx[1] = 16'h0008; tx[2] = 16'h0003; tx[3] = 16'h00FE; lmsg(1, 4); nodrain = nd;
endtask
task automatic read_block();
	blk = (mult > 1 && busy_cmd) ? (left < mult ? left : mult) : 1;
	if (flt == 21) begin lba += blk; left -= blk; regs(8'h5C | (left == 0 ? 8'h02 : 8'h00), 0); lba -= blk; left += blk; repeat (15000) @(posedge c50); end
	for (int s = 0; s < 2 * blk && !dead; s += 2) begin
		for (int i = 0; i < 256; i++) tx[3 + i] = hd[(int'(lba[7:0]) + s/2) * 256 + i];
		if (stack != 0) begin nodrain = 1; if (deep != 0) room(1024 - 131 * (deep - 1)); end
		write_at(16'hF0FF, 256); if (!nodrain) drained(); else if (s % 6 == 0) show();
		if (inword != 0 && (s == 4 || s == 16)) between();
		// the buffer's position is not known: one register read puts it to 0, then the whole block once more
		if (dead && after == "repair") begin dead = 0; read_at(16'hF000, 1); s = -2; end
	end
	if (dead) begin nodrain = 0; return; end
	lba += blk; left -= blk;
	if (flt != 21) regs(8'h5C | (left == 0 ? 8'h02 : 8'h00), 0);
	st = left == 0 ? 0 : 1;
endtask
int ackwait = 0, nack = 0;             // the card takes so many ms for each of the first three writes: no poll, the picture and menu go on
task automatic card();
	nack++;
	if (nack <= 3) for (int i = 0; i < ackwait; i += 25) begin repeat (1250000) @(posedge c50); show(); drained(); end
endtask
task automatic write_block();
	for (int s = 0; s < blk; s++) begin
		read_at(16'hF0FF, 256); if (dead) return;
		for (int i = 0; i < 256; i++) hd[(int'(lba[7:0]) + s) * 256 + i] = rxw[3 + i];
	end
	card(); if (dead) return;
	lba += blk; left -= blk;
	if (left == 0) begin regs(8'h54, 0); st = 0; end
	else begin blk = (busy_cmd && left > mult) ? mult : busy_cmd ? left : 1; regs(8'h5C, 0); end
endtask
task automatic ide(input logic [2:0] r);
	if (r == 3'd6) begin                   // reset: the master is there, no slave, then ready
		tx[3] = 16'h0089; write_at(16'hF006, 1); st = 0; left = 1; blk = 0; lba = 2;
		// Main sends BSY and, once no request stands, ready: with RACE; the other arms take both as one
		if (!dead) regs(race != 0 ? 8'h80 : 8'h50, 8'h01); if (race != 0) st = 3; return;
	end
	if (r == 3'd4) begin
		st = 0; left = rf[1][7:0] == 0 ? 256 : int'(rf[1][7:0]); lba = {4'd0, rf[5][3:0], rf[2], rf[1][15:8]};
		busy_cmd = 0;
		case (rf[5][15:8])
		8'h20: begin read_block(); end
		// 23: the next block without the guest's request
		8'hC4: begin busy_cmd = 1; read_block(); while (flt == 23 && left > 0 && !dead) read_block(); end
		8'h30: begin st = 2; blk = 1; regs(8'h58, 0); end
		8'hC5: begin busy_cmd = 1; st = 2; blk = left < mult ? left : mult; regs(8'h58, 0); end
		8'hC6: begin mult = left; blk = 0; regs(8'h54, 0); end
		default: begin blk = 0; regs(8'h55, 8'h04); end
		endcase
	end
	else if (r == 3'd5) begin
		if (st == 1) read_block(); else if (st == 2) write_block(); else begin blk = 0; regs(8'h55, 8'h04); end
	end
	else fail($sformatf("IDE request %0d", r));
endtask
task automatic floppy(input bit wr);
	automatic int at;
	read_at(16'hF200, 2); if (dead) return;
	at = int'(rxw[3][14:0]) * 256;
	if (at >= 184320) begin fail("a floppy sector past the image"); return; end
	if (stack != 0 && !wr) nodrain = 1;
	if (!wr) for (int h = 0; h < (flt == 24 ? 4 : 2); h++) begin                 // one byte a word, a sector as two records
		for (int i = 0; i < 256; i++) tx[3 + i] = {8'd0, i[0] ? fd[at + 128*h + i/2][15:8] : fd[at + 128*h + i/2][7:0]};
		write_at(flt == 22 && h == 1 ? 16'hF1FF : 16'hF2FF, 256); if (!nodrain) drained(); else if (h == 0) show(); if (dead) begin nodrain = 0; return; end
		if (h[0]) begin nodrain = 0; if (flt != 24) drained(); end
	end
	else for (int h = 0; h < 2; h++) begin
		read_at(16'hF2FF, 256);
		for (int i = 0; i < 128; i++) fd[at + 128*h + i] = {rxw[4 + 2*i][7:0], rxw[3 + 2*i][7:0]};
		if (h == 1) card();
	end
endtask
task automatic freg(input logic [3:0] r, input logic [15:0] v); tx[3] = v; write_at(16'hF200 | 16'(r), 1); endtask
task automatic power_up();             // the core from its load to the guest's first instruction
	automatic int f; automatic logic [15:0] a, d;
	file_open(3, 16'h0000); tx[0] = 16'h0054; tx[1] = 16'hAA55; fmsg(2); fmsg(2); file_close();   // the card's BIOS must be there, or the core waits
	for (int part = 0; part < 2; part++) begin
		file_open(0, part == 0 ? 16'h0000 : 16'hFFF0);
		f = $fopen("rom.hex", "r"); if (f == 0) begin $display("FAIL no rom.hex"); $finish; end
		while ($fscanf(f, "%h %h", a, d) == 2) if ((a >= 16'hFFF0) == (part == 1)) begin tx[0] = 16'h0054; tx[1] = d; fmsg(2); end
		$fclose(f); file_close();
	end
	freg(0, 0); freg(0, 1); freg(1, 0); freg(2, 40); freg(3, 9); freg(4, 720); freg(5, 2);
	set_status(1); drained(); repeat (300) @(posedge c50); set_status(0); drained();
endtask
logic [15:0] req;
`define IDE emu.u_CHIPSET.u_PERIPHERALS.ide
task automatic serve();
	if (race == 7 && opk == 9 && (`IDE.request == 5 || `IDE.status[3])) hold(8'h54);   // the second command comes before the poll that finds the written sector
	drained_poll: begin
		if (flt != 20) drained(); if (dead) return;
		tx[0] = 16'h0063; lmsg(1, 1); req = rxw[0];
	end
	if (req[15:12] != 4'hE) fail($sformatf("the poll's reply %h", req));
	if (req[2:0] != 0) begin
		if (race == 4 && req[2:0] == (opk == 9 ? 5 : 4)) hold(8'h54);
		read_at(16'hF000, 6); if (dead) return; for (int i = 0; i < 6; i++) rf[i] = rxw[3 + i];
		if (race == 6 && !held && op == 2 && req[2:0] == 4) begin held = 1; $display("  the host starts afresh"); drained(); hello(); return; end
		served = req[2:0]; if (served == 6) nrst++; ide(req[2:0]);
	end
	else if (st == 3) begin st = 0; served = 0; if (race == 5) hold(8'h54); regs(8'h50, 8'h01); end
	else if (req[7:6] != 0) floppy(req[7]);
endtask
int npoll = 0, cyc_p; bit paused = 0;
initial begin
	void'($value$plusargs("MODE=%s", mode)); void'($value$plusargs("AFTER=%s", after)); void'($value$plusargs("MENU=%h", menu));
	void'($value$plusargs("WORDCLK=%d", wordclk)); void'($value$plusargs("ROUND=%d", rnd)); void'($value$plusargs("OCLAT=%d", oclat));
	if ($value$plusargs("CUT=%s", at)) void'($sscanf(at, "%h.%d.%d", cuts[0], cuts[1], cuts[2]));
	if ($value$plusargs("RST=%s", at)) void'($sscanf(at, "%h.%d.%d", rsts[0], rsts[1], rsts[2]));
	void'($value$plusargs("STACK=%d", stack)); void'($value$plusargs("INWORD=%d", inword)); void'($value$plusargs("DEEP=%d", deep)); void'($value$plusargs("RACE=%d", race)); void'($value$plusargs("AT=%d", rat)); void'($value$plusargs("LOOK=%d", look)); trace = $test$plusargs("TRACE");
	void'($value$plusargs("LOADACT=%d", loadact)); void'($value$plusargs("PAUSEOP=%d", pauseop));
	void'($value$plusargs("FLT=%d", flt)); void'($value$plusargs("MS=%d", ms)); void'($value$plusargs("ACKWAIT=%d", ackwait)); quiet = $test$plusargs("QUIET");
	$readmemh("hd.hex", hd); $readmemh("fd.hex", fd);
	for (int i = 0; i < 256; i++) fw[i] = rand16();
	#3000 hrst_n = 1; repeat (100) @(posedge c50);
	if (mode != "link") hello();
	power_up();
	forever begin
		serve();
		if (dead) begin
			// the core is loaded again and served by the link alone
			$display("L restart"); dead = 0; mode = "link"; st = 0; mult = 1; rst = 1; repeat (200) @(posedge c50); rst = 0; repeat (100) @(posedge c50); power_up();
		end
		if (npoll++ % 8 == 0) show();
		if (dead) continue;
		if (pauseop != 0 && !paused && op == pauseop) begin
			// the core's reset of the keyboard: until the host has read that byte, hps_io takes no key
			paused = 1; tx[0] = 16'h0021; tx[1] = 0; do begin drained(); lmsg(1, 2); end while (rxw[1][8]);
			key(8'hF0); key(8'h07);     // F12's release
			if (!emu.pause_core) fail("F12 does not pause"); repeat (20000) @(posedge c50);
			cyc_p = cycles; file_open(2, 0); file_part(0); file_part(128); file_close(); repeat (50000) @(posedge c50);
			$display("  a file loaded in the pause, %0d bus cycles of the guest beside it", cycles - cyc_p);
			if (cycles - cyc_p > 4) fail("the pause did not hold");
			key(8'hF0); key(8'h07); if (emu.pause_core) fail("F12 does not end the pause");
		end
		repeat (rnd) @(posedge c50);
	end
end

////////  the guest's side: its reports, its data, the interrupts and requests in their order
wire ide_irq = emu.u_CHIPSET.u_PERIPHERALS.ide.irq, fdc_irq = emu.u_CHIPSET.u_PERIPHERALS.floppy.irq;
int rst0 = 0, op = 0, nop = 0, cycles = 0, words = 0, t_op = 0, opk = 0; logic [63:0] h = 1; bit over = 0;
reg [3:0] cmd0 = 4'hF; reg [19:0] a0; reg [7:0] d0; reg i0 = 0, f0 = 0, dma0 = 0; reg [7:0] r0 = 0;
wire [3:0] cmd = {emu.u_CHIPSET.memory_read_n, emu.u_CHIPSET.memory_write_n, emu.u_CHIPSET.io_read_n, emu.u_CHIPSET.io_write_n};
int cks = 0; always @(posedge c50) cks++;
function automatic void close_op();
	if (race == 7 && opk == 9 && !held) fail("RACE: the second command did not come before the poll");
	if (opk == 6 && race != 0 && nrst == rst0) fail("the drive's reset never reached the host");
	rst0 = nrst;
	if (nop != 0) begin
		$display("L op %0d (%0d): %0d bytes of the disk's data port, %h", nop, opk, words, h);
		$display("T op %0d (%0d) %0d", nop, opk, cks - t_op);
	end
	words = 0; h = 1; t_op = cks;
endfunction
logic [15:0] sum = 0; int nsum = 0;
always @(negedge c50) begin
	if (cmd0 != 4'hF && cmd == 4'hF && !emu.reset_cpu) begin
		if (emu.bios_load_state == 0) cycles++;     // not the file's own writes
		if (cmd0[1:0] != 3 && !dma0 && (a0[15:0] | 16'h0008) == 16'h0308) begin words++; h = (h ^ {40'd0, cmd0, a0[3:0], d0, 8'd0}) * 64'h9E3779B97F4A7C15; h ^= h >> 29; end
		if (!cmd0[0] && !dma0) case (a0[15:0])
			16'h0378: begin close_op(); nop++; op = nop; opk = int'(d0); nev = 0; rseen = 0; end
			16'h037A: begin fail($sformatf("the guest reports error %h in operation %0d", d0, nop)); summary(); end
			16'h0379: begin if (nsum == 0) close_op(); sum = {d0, sum[15:8]}; nsum++; end
			16'h037B: begin
				$display("L end, %0d operations", nop);
				if (filepart == 2 || paused) if (sum != fsum()) fail($sformatf("the file in the machine: sum %h, sent %h", sum, fsum()));
				over = 1; repeat (3) @(negedge c50); summary();
			end
			default: ;
		endcase
	end
	cmd0 = cmd; dma0 = emu.u_CHIPSET.address_enable_n; a0 = emu.u_CHIPSET.address; d0 = emu.u_CHIPSET.internal_data_bus;
	if (ide_irq && !i0) $display("L irq ide");
	if (fdc_irq && !f0) $display("L irq fdc");
	if (emu.mgmt_req != r0 && emu.mgmt_req != 0) $display("L req %h", emu.mgmt_req);
	i0 = ide_irq; f0 = fdc_irq; r0 = emu.mgmt_req;
	if (emu.reset_cpu) begin nop = 0; words = 0; h = 1; nsum = 0; end
end
// the drive itself: the guest's writes to registers 7 and 14, what it reads as status, Main's words, the request
logic [2:0] q_was = 0; logic [7:0] s_was = 0; bit sr_was = 0; int rst_deep = 0, t_req = 0, win = 0; real t0 = 0;
function automatic void tr(input string s); if (trace && opk >= 6) $display("  %9.2f us  %s", $time / 1000.0 - t0, s); endfunction
always @(negedge c50) begin
	if (`IDE.io_wr && `IDE.io_address == 7) begin
		if (opk >= 6 && nev == 0) t0 = $time / 1000.0;
		nev++; if (race == 8 && opk > 10 && nev == 2 && !held) fail("RACE: the answer did not wait"); tr($sformatf("guest writes command %h (status %h, request %b)", `IDE.io_writedata[7:0], `IDE.status, `IDE.request)); end
	if (`IDE.sw_reset && !sr_was) begin tr("guest sets SRST"); if (standing() > rst_deep) rst_deep = standing(); end
	if (`IDE.io_write && nev == 1 && `IDE.io_address == rat) rseen = 1;
	if (!`IDE.sw_reset && sr_was) begin nev++; tr("guest clears SRST"); end
	if (`IDE.mgmt_read && `IDE.mgmt_address == 5) begin tr($sformatf("Main has read the task file: command %h", `IDE.cmd)); end
	if (`IDE.io_read && `IDE.io_address == 7 && `IDE.status != s_was) begin s_was = `IDE.status; tr($sformatf("guest reads status %h", s_was)); end
	if (`IDE.mgmt_poll) tr("Main polls");
	if (`IDE.mgmt_write_i && (`IDE.mgmt_address == 0 || `IDE.mgmt_address == 5)) tr($sformatf("task file, word %0d = %h%s", `IDE.mgmt_address, `IDE.mgmt_writedata, `IDE.mgmt_write ? "" : ": dropped"));
	if (`IDE.request != q_was) tr($sformatf("request %b -> %b, status %h", q_was, `IDE.request, `IDE.status));
	q_was = `IDE.request; sr_was = `IDE.sw_reset;
end
int w_now = 0, w_max = 0;               // io_wait, once the program is loaded
always @(posedge c50) begin
	w_now = hb[37] ? w_now + 1 : 0;
	if (nop != 0 && w_now > w_max) w_max = w_now;
end
task automatic summary();
	$writememh("hd.out", hd); $writememh("fd.out", fd);
	$display("N %0d disk acts on ring 1, %0d on the link; deepest fill %0d words; longest wait for a record %0d ns; ioctl_wait at most %0d ns; %0d UIO, %0d and %0d menu words; %0d ms",
		n_ring, n_link, deepest, t_play * 20, w_max * 20, seen0, seen2, seen3, $time / 1000000);
	if (inword != 0) $display("I %0d link messages between two sectors of a block", nin);
	if (rst_deep > 0) $display("R the drive's reset with %0d ring words standing", rst_deep);
	if (errors == 0 && over) $display("OK"); else $display("BAD (%0d errors%s)", errors, over ? "" : ", the guest did not finish");
	$finish;
endtask
initial begin repeat (ms) #1_000_000; $display("FAIL time is up in operation %0d", nop); errors++; summary(); end
endmodule

// the memory chip, the RAM macro and the card's planes, which no test here looks at
module sdram_chip (input wire clk, input wire cs, input wire ras, input wire cas, input wire we, input wire [12:0] a,
	input wire [1:0] ba, input wire [1:0] dqm, inout wire [15:0] dq);
	reg [15:0] mem [0:(1<<24)-1];
	reg [12:0] row [0:3];
	reg [15:0] q = 16'd0, r1 = 16'd0, dq_d = 16'd0;
	reg oe = 1'b0, v1 = 1'b0, ck = 1'b0;
	reg [20:0] cmd_d = '1;
	int reads = 0, writes = 0, refs = 0;
	// pins 3 ns after the FPGA's edge, the clock 2 ns (the DE10's clock has no phase of its own); data from tAC after the second edge on
	wire [20:0] cmd = {cs, ras, cas, we, a, ba, dqm};
	always @(cmd) cmd_d <= #3 cmd;
	always @(dq)  dq_d  <= #3 dq;
	always @(clk) ck    <= #2 clk;
	assign dq = oe ? q : 16'hZZZZ;
	wire [1:0] b = cmd_d[3:2];
	wire [23:0] key = {b, row[b], cmd_d[12:4]};
	always @(posedge ck) begin
		v1 <= 1'b0;
		q  <= #6 r1;
		oe <= #6 v1;
		case (cmd_d[20:17])
		4'b0011: row[b] <= cmd_d[16:4];
		4'b0101: begin v1 <= 1'b1; r1 <= mem[key]; reads++; end
		4'b0100: begin
			writes++;
			if (!cmd_d[0]) mem[key][7:0]  <= dq_d[7:0];
			if (!cmd_d[1]) mem[key][15:8] <= dq_d[15:8];
		end
		4'b0001: refs++;
		default: ;
		endcase
	end
endmodule
module altera_syncram #(
	parameter operation_mode = "", ram_block_type = "", intended_device_family = "", lpm_type = "", init_file = "",
	parameter outdata_reg_a = "", outdata_reg_b = "", outdata_aclr_a = "", outdata_aclr_b = "", address_reg_b = "",
	parameter clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	parameter read_during_write_mode_port_a = "", read_during_write_mode_mixed_ports = "", power_up_uninitialized = "",
	parameter width_a = 8, widthad_a = 8, numwords_a = 256, width_b = 8, widthad_b = 8, numwords_b = 256
) (
	input wire clock0, input wire clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a,
	input wire wren_a, output logic [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output logic [width_b-1:0] q_b
);
	logic [width_a-1:0] m [0:numwords_a-1];
	initial if (outdata_reg_a == "CLOCK0" || outdata_reg_b == "CLOCK1") begin $display("an output register"); $display("BAD"); $finish; end
	always @(posedge clock0) begin
		if (wren_a) m[address_a] <= data_a;
		q_a <= wren_a ? ~data_a : m[address_a];       // DONT_CARE while writing: make it wrong
	end
	generate if (operation_mode == "DUAL_PORT") always @(posedge clock1) q_b <= m[address_b]; endgenerate
endmodule
module altsyncram #(
	parameter address_reg_b = "", clock_enable_input_a = "", clock_enable_input_b = "", clock_enable_output_a = "", clock_enable_output_b = "",
	indata_reg_b = "", intended_device_family = "", lpm_type = "", numwords_a = 65536, numwords_b = 65536, operation_mode = "",
	outdata_aclr_a = "", outdata_aclr_b = "", outdata_reg_a = "", outdata_reg_b = "", power_up_uninitialized = "", ram_block_type = "",
	read_during_write_mode_mixed_ports = "", read_during_write_mode_port_a = "", read_during_write_mode_port_b = "", widthad_a = 16,
	widthad_b = 16, width_a = 8, width_b = 8, width_byteena_a = 1, width_byteena_b = 1, wrcontrol_wraddress_reg_b = ""
) (input wire clock0, clock1, wren_a, wren_b, input wire [widthad_a-1:0] address_a, address_b,
	input wire [7:0] data_a, data_b, output wire [7:0] q_a, q_b, input wire aclr0, aclr1, addressstall_a, addressstall_b, byteena_a, byteena_b,
	clocken0, clocken1, clocken2, clocken3, output wire eccstatus, input wire rden_a, rden_b);
assign q_a = 8'd0, q_b = 8'd0, eccstatus = 1'b0;
endmodule
module mm_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, output wire outclk);
assign outclk = clkselect ? inclk1x : inclk0x;
endmodule
