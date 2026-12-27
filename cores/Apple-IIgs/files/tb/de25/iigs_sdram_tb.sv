// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram_burst.sv as the DE25 build reads it: against a strict chip with assumed board delays (P the PLL's phase, DC the
// clock's extra delay to the chip, DI the pins'), and clock for clock against upstream's text (sdram_burst_ref): every ack must
// rise on the same clock, but ch3's, which may be one clock late right behind a refresh. Traffic as the core's: ch0 writes with
// ch3 reads (native) or ch1 lines (accelerated), or ch2 uploads.
`timescale 1ps/1ps
module iigs_sdram_tb;
parameter int P = 6000, DC = 0, DI = 1200, N = 60000;
localparam int T = 8730;                 // 114.545 MHz

bit clk = 0, clk_sys = 0, clk_pin = 0;
int tick = 0;
initial forever begin
	clk = 1; if (tick % 8 == 0) clk_sys = 1;
	if (tick % 8 == 4) clk_sys = 0;
	tick++;
	#(T/2) clk = 0; #(T - T/2);
end
initial begin #(P); forever begin clk_pin = 1; #(T/2) clk_pin = 0; #(T - T/2); end end   // its own loop: Verilator loses edges of a longer `<= #`

int errors = 0;
function automatic void err(string s);
	errors++;
	if (errors <= 10) $display("FAIL %s at %0t ps", s, $time);
endfunction

bit init = 1;
wire  [15:0] dq, dq_ref;
wire  [12:0] a;  wire [1:0] ba;  wire dqml, dqmh, ncs, nwe, nras, ncas, cke, sdclk;
logic [24:1] addr0 = 0, addr1 = 0, addr2 = 0, addr3 = 0;
logic        wrl0 = 0, wrh0 = 0, wrl2 = 0, wrh2 = 0;
logic [15:0] din0 = 0, din2 = 0;
logic        req0 = 0, req1 = 0, req2 = 0, req3 = 0;
wire         ack0, ack1, ack2, ack3, r_ack0, r_ack1, r_ack2, r_ack3;
wire [127:0] line;
wire  [15:0] word;
wire         ready;

sdram_burst dut (
	.SDRAM_DQ(dq), .SDRAM_A(a), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh), .SDRAM_BA(ba), .SDRAM_nCS(ncs), .SDRAM_nWE(nwe),
	.SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_CLK(sdclk), .SDRAM_CKE(cke), .clk_pin(clk_pin), .ready(ready), .init(init), .clk(clk),
	.addr0, .wrl0, .wrh0, .din0, .dout0(), .req0, .ack0, .addr1, .wrl1(1'b0), .wrh1(1'b0), .din1(16'd0), .dout1(line), .req1, .ack1,
	.addr2, .wrl2, .wrh2, .din2, .dout2(), .req2, .ack2, .addr3, .dout3(word), .req3, .ack3);
sdram_burst_ref ref_ (
	.SDRAM_DQ(dq_ref), .SDRAM_A(), .SDRAM_DQML(), .SDRAM_DQMH(), .SDRAM_BA(), .SDRAM_nCS(), .SDRAM_nWE(),
	.SDRAM_nRAS(), .SDRAM_nCAS(), .SDRAM_CLK(), .SDRAM_CKE(), .init(init), .clk(clk),
	.addr0, .wrl0, .wrh0, .din0, .dout0(), .req0, .ack0(r_ack0), .addr1, .wrl1(1'b0), .wrh1(1'b0), .din1(16'd0), .dout1(), .req1, .ack1(r_ack1),
	.addr2, .wrl2, .wrh2, .din2, .dout2(), .req2, .ack2(r_ack2), .addr3, .dout3(), .req3, .ack3(r_ack3));

// ---- the board and the chip ----
logic [20:0] cmd_d = '1; logic [15:0] di_d = 0, do_d = 0; logic [15:0] do0; logic oe0, oe_d = 0; bit pin_d = 0;
always @(sdclk) pin_d <= #(DC) sdclk;
always @(ncs, nras, ncas, nwe, ba, a, dqmh, dqml) cmd_d <= #(DI) {ncs, nras, ncas, nwe, ba, a, dqmh, dqml};
always @(dut.dq_out, dut.dq_oe) di_d <= #(DI) dut.dq_oe ? dut.dq_out : ~dut.dq_out;
always @(do0, oe0) begin do_d <= #(DI) do0; oe_d <= #(DI) oe0; end
assign dq = oe_d ? do_d : 16'hzzzz;
always @(posedge clk) if (ready && !chip.mode_set) err("ready before the chip's mode is set");
always @(posedge clk) if (oe_d && dut.dq_oe) err("the FPGA and the chip both drive DQ");
iigs_sdram_model chip (.clk(pin_d), .cs_n(cmd_d[20]), .ras_n(cmd_d[19]), .cas_n(cmd_d[18]), .we_n(cmd_d[17]),
	.ba(cmd_d[16:15]), .a(cmd_d[14:2]), .dqm(cmd_d[1:0]), .di(di_d), .dout(do0), .oe(oe0));

// ---- lockstep ----
bit run = 0, was3 = 0;
int ack3_late = 0, lat = 0, lat_ref = 0, worst = 0, worst_ref = 0, held = 0;
always @(negedge clk) if (run) begin
	if (ack0 != r_ack0) err("ack0 is not on upstream's clock");
	if (ack1 != r_ack1) err("ack1 is not on upstream's clock");
	if (ack2 != r_ack2) err("ack2 is not on upstream's clock");
	if ((dut.state == 0) != (ref_.state == 0)) err("a round does not end on upstream's clock");
	if (ack3 != r_ack3) begin
		if (was3 || !dut.late) err("ack3 is late, and not by one clock behind a refresh");
		ack3_late++;
	end
	was3 = ack3 != r_ack3;
	if (dut.state == 30) held++;
	if (req3 != ack3)   begin lat++;     if (lat > worst) worst = lat; end             else lat = 0;
	if (req3 != r_ack3) begin lat_ref++; if (lat_ref > worst_ref) worst_ref = lat_ref; end else lat_ref = 0;
end

// ---- traffic, on clk_sys, acks through two registers as in Apple-IIgs.sv ----
logic [1:0] s0 = 0, s1 = 0, s2 = 0, s3 = 0;
logic [15:0] shadow [int];
int phase = 0, count = 0, g0 = 5, g1 = 9, g2 = 3, gap3 = 11;     // phase 0 native, 1 accelerated, 2 upload
bit b1 = 0, b3 = 0;
logic [15:0] want1 [8], want3;
function automatic logic [15:0] sh(int ad); return shadow.exists(ad) ? shadow[ad] : 16'hDEAD; endfunction
function automatic logic [24:1] pick(); return 24'({$urandom_range(3), 23'($urandom_range(7)) * 23'd1024 + 23'($urandom_range(95))}); endfunction
function automatic void put(int ad, logic [15:0] d, bit l, bit h);
	automatic logic [15:0] w = sh(ad);
	if (l) w[7:0] = d[7:0];
	if (h) w[15:8] = d[15:8];
	shadow[ad] = w;
endfunction
always @(posedge clk_sys) begin
	s0 <= {s0[0], ack0}; s1 <= {s1[0], ack1}; s2 <= {s2[0], ack2}; s3 <= {s3[0], ack3};
	if (run) begin
		automatic logic [24:1] ad; automatic logic [15:0] d; automatic int be;
		// a word may be the one before or after a write that was asked for while the read waited
		if (b1 && s1[1] == req1) begin
			b1 <= 0; count <= count + 1;
			for (int i = 0; i < 8; i++) if (line[i*16 +: 16] != want1[i] && line[i*16 +: 16] != sh(int'({addr1[24:4], 3'(i)}))) err("ch1 line");
		end
		if (b3 && s3[1] == req3) begin
			b3 <= 0; count <= count + 1;
			if (word != want3 && word != sh(int'(addr3))) err("ch3 word");
		end
		be = $urandom_range(1, 3);
		if (phase != 2 && s0[1] == req0) begin
			if (g0 > 0) g0 <= g0 - 1;
			else begin ad = pick(); d = 16'($urandom); addr0 <= ad; din0 <= d; wrl0 <= be[0]; wrh0 <= be[1]; req0 <= ~req0; g0 <= $urandom_range(12); put(int'(ad), d, be[0], be[1]); end
		end
		if (phase == 2 && s2[1] == req2) begin
			if (g2 > 0) g2 <= g2 - 1;
			else begin ad = pick(); d = 16'($urandom); addr2 <= ad; din2 <= d; wrl2 <= be[0]; wrh2 <= be[1]; req2 <= ~req2; g2 <= $urandom_range(3); put(int'(ad), d, be[0], be[1]); count <= count + 1; end
		end
		if (phase == 1 && !b1) begin
			if (g1 > 0) g1 <= g1 - 1;
			else begin ad = pick(); addr1 <= ad; req1 <= ~req1; b1 <= 1; g1 <= $urandom_range(12); for (int i = 0; i < 8; i++) want1[i] = sh(int'({ad[24:4], 3'(i)})); end
		end
		if (phase == 0 && !b3) begin
			if (gap3 > 0) gap3 <= gap3 - 1;
			else begin ad = pick(); addr3 <= ad; req3 <= ~req3; b3 <= 1; gap3 <= $urandom_range(12); want3 = sh(int'(ad)); end
		end
	end
end

int total, cerr;
longint gap;
initial begin
	#1000000 init = 0;
	wait (chip.mode_set); repeat (400) @(posedge clk_sys);     // both controllers have taken the same refresh by now
	if (!ready) err("ready did not rise");
	run = 1;
	for (int k = 0; k < 12; k++) begin                        // the phases in turn, each drained before the next
		automatic int upto = count + N / 12;
		phase = k % 3;
		wait (count >= upto);
		phase = 3; repeat (60) @(posedge clk_sys);
	end
	run = 0;
	foreach (shadow[i]) begin
		automatic logic [23:0] c = 24'(i);
		if ((chip.mem.exists(c) ? chip.mem[c] : 16'hDEAD) != shadow[i]) begin err($sformatf("word %h was not written", i)); break; end
	end
	gap = chip.worst / 1000;
	init = 1; repeat (3) @(posedge clk_sys);                    // a loss of lock: ready falls, and stays low through a new start-up
	if (ready) err("ready stays high without a lock");
	chip.power_up();                                            // the chip wants its whole start-up again
	init = 0; repeat (32000) begin @(posedge clk); if (ready) err("ready rises before the start-up is over"); end
	wait (ready);
	repeat (400) @(posedge clk_sys);                            // it runs again: refreshes, and one word written and read
	if (!chip.mode_set) err("the chip's mode is not set again");
	addr0 = 24'h12345; din0 = 16'hC3A5; {wrl0, wrh0} = 2'b11; req0 = ~req0; wait (ack0 == req0); repeat (4) @(posedge clk_sys);
	addr3 = 24'h12345; req3 = ~req3; wait (ack3 == req3); repeat (2) @(posedge clk_sys);
	if (word != 16'hC3A5) err("no traffic after the second start-up");
	cerr = chip.errors;
	if (held < 20) err("too few rounds behind a refresh");
	if (worst != worst_ref) err($sformatf("the worst native read takes %0d clocks, upstream's %0d", worst, worst_ref));
	if (chip.reads < 1000 || chip.writes < 1000) err("too little traffic");
	total = errors + cerr;
	$display("%s P=%0d DC=%0d DI=%0d: reads %0d, writes %0d, refreshes %0d (gap %0d ns), held %0d, ack3 one late %0d, worst native read %0d clocks (upstream %0d), errors %0d",
		total == 0 ? "PASS" : "FAIL", P, DC, DI, chip.reads, chip.writes, chip.refreshes, gap, held, ack3_late, worst, worst_ref, total);
	$finish;
end
initial begin #(64'd200000000000) $display("FAIL time limit"); $finish; end
endmodule
