// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/peripheral/sdram.sv as the DE25 build reads it, against two strict chips with assumed board delays: the RAM fill of
// rtl/memory_upload.sv (many short ones, so a refresh falls on every phase), CPU accesses of the Z80 and the R800 with the
// data taken on the 3rd clk_core edge, and ch2 and ch4 traffic beside them. ch3 (SRAM save): msx_upstream.sh.
`timescale 1ps/1ps
module msx_sdram_tb;
parameter int P = 6747, DC = 2300, DI = 1200, FILLS = 400, NCPU = 40000, NO_TRAS_LOCKOUT = 0;
localparam int T = 11640;                // 85.909 MHz
localparam int A1 = 0, A2 = 32'h1000000, A4 = 32'h5000000;     // regions of ch1, ch2 and ch4 (ch4 in chip 1)

bit clk = 0, clk_core = 0, clk_pin = 0;
int tick = 0;
initial forever begin
	clk = 1; if (tick % 4 == 0) clk_core = 1;
	if (tick % 4 == 2) clk_core = 0;
	tick++;
	#(T/2) clk = 0; #(T - T/2);
end
// in four steps, each shorter than half a period: Verilator 5.053 keeps one value for each delayed assignment, so a longer
// delay delivers the next edge's value and the clock came out inverted
localparam int D4 = (P + DC) / 4;
bit c1 = 0, c2 = 0, c3 = 0;
always @(clk) c1 <= #(D4) clk;
always @(c1)  c2 <= #(D4) c1;
always @(c2)  c3 <= #(D4) c2;
always @(c3)  clk_pin <= #(P + DC - 3 * D4) c3;
longint t_clk0 = 0;
always @(posedge clk) t_clk0 = $time;
initial begin                                 // the pin's clock must really be P + DC late, modulo the period
	#(20 * T);
	repeat (5) begin @(posedge clk_pin); if (($time - t_clk0) % T != (P + DC) % T) err("SDRAM_CLK is not at its phase"); end
end

int errors = 0;
function automatic void err(string s);
	errors++;
	if (errors <= 10) $display("FAIL %s at %0t ps", s, $time);
endfunction
function automatic logic [7:0] hash(int a, int s); return 8'((a * 32'h9E3779B1 + s * 32'h85EBCA6B) >> 17); endfunction

// ---- the controller and the chips ----
bit init = 1;
logic core_phase = 0;
wire [15:0] dq;
wire [12:0] a;  wire [1:0] ba;  wire dqml, dqmh, ncs, nwe, nras, ncas, cke;
memory_bus_if ch1();
logic [26:0] ch2_addr = 0, ch4_addr = 0;
logic  [7:0] ch2_din = 0, ch4_din = 0;
wire   [7:0] ch2_dout;
wire  [15:0] ch4_dout;
logic        ch2_req = 0, ch2_rnw = 1, ch4_req = 0, ch4_rnw = 1, cpu_phase_next = 0, ch1_new = 0, ch1_free = 0;
wire         ch2_ready, ch2_done, ch4_done;
always @(posedge clk_core) core_phase <= ~core_phase;

sdram dut (
	.init(init), .clk(clk), .core_phase(core_phase), .doRefresh(1'b0),
	.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh), .SDRAM_BA(ba), .SDRAM_nCS(ncs), .SDRAM_nWE(nwe),
	.SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_CKE(cke), .memory_bus_ch1(ch1),
	.ch2_addr, .ch2_dout, .ch2_din, .ch2_req, .ch2_rnw, .ch2_ready, .ch2_done,
	.ch3_addr(27'd0), .ch3_dout(), .ch3_din(8'd0), .ch3_req(1'b0), .ch3_rnw(1'b1), .ch3_ready(), .ch3_done(),
	.ch4_addr, .ch4_dout, .ch4_din, .ch4_req, .ch4_rnw, .ch4_done, .cpu_phase_next, .ch1_new, .ch1_free
);

logic [20:0] cmd_d; logic [15:0] di_d, do0, do1, do_d = 0; logic oe0, oe1, oe_d = 0;
initial begin cmd_d = '1; di_d = 0; end
always @(ncs, nras, ncas, nwe, ba, a, dqmh, dqml) cmd_d <= #(DI) {ncs, nras, ncas, nwe, ba, a, dqmh, dqml};
always @(dut.dq_o, dut.dq_oe) di_d <= #(DI) dut.dq_oe ? dut.dq_o : ~dut.dq_o;
always @(do0, do1, oe0, oe1) begin do_d <= #(DI) oe0 ? do0 : do1; oe_d <= #(DI) oe0 | oe1; end
assign dq = oe_d ? do_d : 16'hzzzz;
always @(posedge clk) if (oe_d && dut.dq_oe) err("the FPGA and a chip both drive DQ");
msx_sdram_model #(.NAME(0), .NO_TRAS_LOCKOUT(NO_TRAS_LOCKOUT)) chip0 (.clk(clk_pin), .cs_n( cmd_d[20]), .ras_n(cmd_d[19]), .cas_n(cmd_d[18]), .we_n(cmd_d[17]),
	.ba(cmd_d[16:15]), .a(cmd_d[14:2]), .dqm(cmd_d[1:0]), .di(di_d), .dout(do0), .oe(oe0));
msx_sdram_model #(.NAME(1), .NO_TRAS_LOCKOUT(NO_TRAS_LOCKOUT)) chip1 (.clk(clk_pin), .cs_n(~cmd_d[20]), .ras_n(cmd_d[19]), .cas_n(cmd_d[18]), .we_n(cmd_d[17]),
	.ba(cmd_d[16:15]), .a(cmd_d[14:2]), .dqm(cmd_d[1:0]), .di(di_d), .dout(do1), .oe(oe1));

// ---- ch1: the fill or the CPU ----
logic [7:0] ref1 [int];
bit   filling = 0, cpu = 0, r800 = 0, ram_ce = 0;
int   faddr = 0, fleft = 0, seed = 0;
int   left = 0, len = 0, cnt = 0, since = 0, naccess = 0, late = 0;
logic [7:0] want; bit chk = 0;
logic cs = 0, rnw = 1; logic [26:0] caddr = 0; logic [7:0] cdata = 0;
assign ch1.ram_cs  = filling ? ram_ce : cs;
assign ch1.rnw     = filling ? 1'b0 : rnw;
assign ch1.addr    = filling ? 27'(faddr) : caddr;
assign ch1.data    = filling ? hash(faddr, seed) : cdata;
assign ch1.sram_cs = 1'b0;

always @(posedge clk_core) if (filling) begin          // memory_upload.sv, STATE_FILL_RAM
	ram_ce <= 0;
	if (ram_ce) faddr <= faddr + 1;
	if (ch1.sdram_ready && !ram_ce && fleft > 0) begin fleft <= fleft - 1; ram_ce <= 1; end
	if (ram_ce) ref1[faddr] = hash(faddr, seed);
end else if (cpu) begin
	automatic int k = left - 1, ad, l;
	ch1_new <= 0;
	cnt <= cnt + 1;
	if (chk && cnt == 2) begin                          // the 3rd clk_core edge after the start
		chk = 0;
		if (ch1.q != want) begin late++; err($sformatf("CPU read %h is %h, not %h", caddr, ch1.q, want)); end
	end
	if (k <= 0) begin
		l = r800 ? 3 : (6 << ($urandom % 3));
		since <= since + 1;
		// an opcode fetch has 4 clk_core, and its third is the refresh's only room; no instruction makes more than 6 accesses
		if (r800 && since >= 5) begin l = 4; since <= 0; end
		cnt <= 0; cs <= 1; ch1_new <= 1; naccess <= naccess + 1;
		ad = ($urandom % FILLS) * 200 + ($urandom % 200);
		if ($urandom % 2 == 1) ad += 32'h4000000;
		caddr <= 27'(A1 + ad); rnw <= $urandom % 5 != 0; cdata <= 8'($urandom);
		k = l; len <= l;
	end else if (!r800 && k == len - 3) cs <= 0;
	left <= k; cpu_phase_next <= k == 1; ch1_free <= r800 && k == 1;
end else begin cs <= 0; ch1_new <= 0; ch1_free <= 0; cpu_phase_next <= 0; left <= 0; chk = 0; end
always @(negedge clk_core) if (cpu && cs && ch1_new) begin    // the access as it stands: what a read has to give
	if (rnw) begin chk = ref1.exists(int'(caddr)); if (chk) want = ref1[int'(caddr)]; end
	else begin chk = 0; ref1[int'(caddr)] = cdata; end
end

// ---- ch2 (byte reads and writes) and ch4 (byte writes, then word reads) ----
bit side = 0;
logic [7:0] ref2 [int], ref4 [int];
int n2 = 0, n4 = 0, gap2 = 0, gap4 = 0;
always @(posedge clk_core) if (side) begin
	if (ch2_req && ch2_done && !ch2_rnw) begin ref2[int'(ch2_addr)] = ch2_din; ch2_req <= 0; n2++; gap2 <= $urandom % 40; end
	else if (ch2_req && ch2_rnw && ch2_ready) begin
		if (ref2.exists(int'(ch2_addr)) && ch2_dout != ref2[int'(ch2_addr)]) err("ch2 read");
		ch2_req <= 0; n2++; gap2 <= $urandom % 40;
	end else if (!ch2_req) begin
		if (gap2 > 0) gap2 <= gap2 - 1;
		else begin ch2_req <= 1; ch2_rnw <= $urandom % 2; ch2_addr <= 27'(A2 + $urandom % 300); ch2_din <= 8'($urandom); end
	end
	if (ch4_req && ch4_done) begin
		if (!ch4_rnw) ref4[int'(ch4_addr)] = ch4_din;
		else if (ref4.exists(int'(ch4_addr)) && ref4.exists(int'(ch4_addr ^ 1)) &&
		         ch4_dout != {ref4[int'(ch4_addr | 1)], ref4[int'(ch4_addr & ~27'd1)]}) err("ch4 read");
		ch4_req <= 0; n4++; gap4 <= $urandom % 6;
	end else if (!ch4_req) begin
		if (gap4 > 0) gap4 <= gap4 - 1;
		else begin ch4_req <= 1; ch4_rnw <= $urandom % 4 != 0; ch4_addr <= 27'(A4 + $urandom % 64); ch4_din <= 8'($urandom); end
	end
end

task automatic core(int n); repeat (n) @(posedge clk_core); endtask
function automatic logic [7:0] chip_byte(int ad);
	automatic logic [24:0] k = {ad[24:23], ad[22:10], ad[25], ad[9:1]};
	automatic logic [15:0] w = 16'hDEAD;
	if (ad[26]) begin if (chip1.mem.exists(k)) w = chip1.mem[k]; end
	else if (chip0.mem.exists(k)) w = chip0.mem[k];
	return ad[0] ? w[15:8] : w[7:0];
endfunction

int lost = 0, r800_late, total, ph = 0;
initial begin
	// The refresh counter steps by 500, a multiple of 4: its phase against clk_core is fixed by the end of init, for the whole run
	void'($value$plusargs("ph=%d", ph));
	#1000000; @(posedge clk_core); repeat (ph) @(posedge clk); #1 init = 0;
	wait (chip1.mode_set); core(200);
	for (int f = 0; f < 2 * FILLS; f++) begin          // half of them in chip 1
		seed = f; faddr = A1 + (f % FILLS) * 200 + (f >= FILLS ? 32'h4000000 : 0); fleft = 200;
		@(posedge clk_core) filling <= 1;
		wait (fleft == 0); core(12);
		@(posedge clk_core) filling <= 0;
		core(3 + $urandom % 150);
	end
	foreach (ref1[i]) if (chip_byte(i) != ref1[i]) lost++;
	if (lost != 0) err($sformatf("%0d bytes of the fill were not written", lost));
	if (ref1.size() != 2 * FILLS * 200) err("the fill did not issue every byte");
	side = 1;
	@(posedge clk_core) cpu <= 1;                      // Z80: 6, 12 or 24 clk_core an access
	wait (naccess >= NCPU); r800_late = late;
	@(posedge clk_core) begin cpu <= 0; end core(30);
	@(posedge clk_core) begin r800 <= 1; cpu <= 1; end // R800: every 3 clk_core
	wait (naccess >= 2 * NCPU);
	@(posedge clk_core) cpu <= 0; core(60);
	foreach (ref1[i]) if (chip_byte(i) != ref1[i]) begin err($sformatf("byte %h after the CPU", i)); break; end
	total = errors + chip0.errors + chip1.errors;
	$display("%s DC=%0d DI=%0d P=%0d ph=%0d: refresh gap %0d and %0d ns, reads %0d, writes %0d, ch2 %0d, ch4 %0d, late Z80 %0d R800 %0d, errors %0d",
		total == 0 ? "PASS" : "FAIL", DC, DI, P, ph, chip0.worst / 1000, chip1.worst / 1000, chip0.reads + chip1.reads,
		chip0.writes + chip1.writes, n2, n4, r800_late, late - r800_late, total);
	$display("tRAS: %0d of %0d accesses rely on the chip holding its auto precharge back%s", chip0.n_tras_dep + chip1.n_tras_dep,
		chip0.n_ap + chip1.n_ap, NO_TRAS_LOCKOUT != 0 ? " (here it does not)" : "");
	if (n2 < 100 || n4 < 100) $display("FAIL ch2 or ch4 did not run");
	$finish;
end
initial begin #(64'd400000000000) $display("FAIL time limit"); $finish; end
endmodule
