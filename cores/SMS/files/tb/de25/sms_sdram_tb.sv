// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.sv's DE25 text on a strict chip at pin level (tb/de25/sms_sdram.sh), in lockstep with the DE10 text on an
// ideal chip: same dout, rd_rdy and we_ack on every clock, every read right, then a download as fast as the link can go.
`timescale 1ps/1ps
module sms_sdram_tb;
parameter integer T = 18624, P = 14500;      // clk period; SDRAM clock phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk_sys's; pin to register
parameter integer SLOT10 = 0, GAP = 2, N = 4000, NDL = 6000, SEED = 1, T_AC = 6000;

reg clk = 0; always #(T/2) clk = ~clk;
reg sdclk = 0, idclk = 0;
always @(clk) begin sdclk <= #(P + DC) clk; idclk <= #(17500) clk; end

wire ce_cpu, ce_vdp, ce_pix, ce_sp;
sms_ce ce(.clk_sys(clk), .hold(1'b0), .hold_s(), .ce_cpu(ce_cpu), .ce_vdp(ce_vdp), .ce_pix(ce_pix), .ce_sp(ce_sp));
wire clkref = SLOT10 ? ce_pix : ce_cpu;

reg         init = 1, rd = 0, we = 0;
reg  [24:0] raddr = 0, waddr = 0;
reg   [7:0] din = 0;

// ---- the DE25 text, its pins delayed to and from the strict chip
wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, CKE;
wire  [7:0] dout; wire rdy, ack, parked;
sdram #(.INIT_WAIT(14'd12287)) dut(.SDRAM_DQ(dqf), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA),
	.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(CKE), .init(init), .clk(clk),
	.clkref(clkref), .raddr(raddr), .rd(rd), .rd_rdy(rdy), .dout(dout), .waddr(waddr), .din(din), .we(we),
	.we_ack(ack), .pause(1'b0), .parked(parked));
reg  [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
sms_sdram_model #(.T_AC(T_AC)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p), .we_n(nWE_p), .ba(BA_p),
	.a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

// ---- upstream's text (renamed by the script), ideal pins; its 5-slot init is upstream's, so that chip is lenient
wire [15:0] dq0; wire [12:0] A0; wire [1:0] BA0; wire DQML0, DQMH0, nCS0, nWE0, nRAS0, nCAS0, CKE0;
wire  [7:0] dout0; wire rdy0, ack0;
sdram_de10 ref0(.SDRAM_DQ(dq0), .SDRAM_A(A0), .SDRAM_DQML(DQML0), .SDRAM_DQMH(DQMH0), .SDRAM_BA(BA0), .SDRAM_nCS(nCS0),
	.SDRAM_nWE(nWE0), .SDRAM_nRAS(nRAS0), .SDRAM_nCAS(nCAS0), .SDRAM_CKE(CKE0), .init(init), .clk(clk), .clkref(clkref),
	.raddr(raddr), .rd(rd), .rd_rdy(rdy0), .dout(dout0), .waddr(waddr), .din(din), .we(we), .we_ack(ack0));
sms_sdram_model #(.STRICT_INIT(0), .REF_GAP(2000000000)) chip0(.clk(idclk), .cs_n(nCS0), .ras_n(nRAS0), .cas_n(nCAS0),
	.we_n(nWE0), .ba(BA0), .a(A0), .dqm({DQMH0, DQML0}), .dq(dq0));

// ---- addresses: 1024 distinct places over every bank, both halves of the column range, many rows
function [24:0] place(input integer i); begin
	place = 0;
	place[24:23] = i[1:0]; place[22] = i[2]; place[18:12] = i[9:3]; place[11:9] = i[2:0] ^ i[5:3];
	place[8:1] = i * 37; place[0] = i[0] ^ i[4];
end endfunction
reg [7:0] gold [0:1023];
integer i, k, bad = 0, lock = 0, lockbad = 0, seed = SEED, r0;
reg     cmp = 0;
always @(negedge clk) if (cmp) begin
	lock = lock + 1;
	if (dout !== dout0 || rdy !== rdy0 || ack !== ack0) begin
		lockbad = lockbad + 1;
		if (lockbad < 5) $display("LOCKSTEP at %0t: dout %h/%h rdy %b/%b ack %b/%b", $time, dout, dout0, rdy, rdy0, ack, ack0);
	end
end
task automatic put(input [24:0] ad, input [7:0] v); begin
	@(posedge clk); waddr <= ad; din <= v; we <= ~we; @(posedge clk); #1;
	while (we != ack || (cmp && we != ack0)) begin @(posedge clk); #1; end
end endtask
// a CPU read as the Z80 makes one: address and rd after an enable, the byte taken at the next enable after a slot
task automatic get(input [24:0] ad, input [7:0] want, input integer idle); begin
	do @(posedge clk); while (!clkref);
	raddr <= ad; rd <= 1;
	do @(posedge clk); while (!clkref);
	if (dout !== want) begin
		bad = bad + 1;
		if (bad < 5) $display("READ %h: %h, wanted %h at %0t", ad, dout, want, $time);
	end
	do @(posedge clk); while (!clkref);
	rd <= 0;
	repeat (idle + 1) do @(posedge clk); while (!clkref);
end endtask
initial begin
	#(T * 20 + 3) init = 0;
	// asked for during init: served after it (the DE10 text acks it unwritten)
	raddr <= place(5);
	put(place(5), 8'hc3);
	if (!chip.mode_set) begin bad = bad + 1; $display("a write was acked during init"); end
	gold[5] = 8'hc3;
	put(place(5), 8'hc3);
	wait (we == ack0);
	for (i = 0; i < 1024; i = i + 1) begin gold[i] = $random(seed); put(place(i), gold[i]); repeat (20) @(posedge clk); end
	get(place(0), gold[0], 0);
	@(posedge clk) cmp = 1;
	for (i = 0; i < N; i = i + 1) begin
		k = $unsigned($random(seed)) % 1024;
		case ($unsigned($random(seed)) % 8)
			0: begin gold[k] = $random(seed); put(place(k), gold[k]); end
			default: get(place(k), gold[k], $unsigned($random(seed)) % 3);
		endcase
	end
	cmp = 0;
	// a download: the next byte GAP clocks after ioctl_wait falls (SMS.sv's romwr state machine)
	chip.worst = 0; r0 = chip.refreshes;
	for (i = 0; i < NDL; i = i + 1) begin
		repeat (GAP) @(posedge clk);
		waddr <= i; din <= i * 7 + (i >> 8); we <= ~we; @(posedge clk); #1;
		while (we != ack) begin @(posedge clk); #1; end
		@(posedge clk);
	end
	$display("download: %0d bytes, %0d refreshes, longest gap %0d ns", NDL, chip.refreshes - r0, chip.worst / 1000);
	for (i = 0; i < NDL; i = i + 7) get(i, i * 7 + (i >> 8), 0);
	if (bad == 0 && lockbad == 0 && chip.errors == 0 && chip0.errors == 0 && clash == 0 && lock > N * 10)
		$display("PASS T %0d P %0d DC %0d DI %0d SLOT10 %0d: %0d reads, %0d clocks in lockstep", T, P, DC, DI, SLOT10, chip.reads, lock);
	else $display("FAIL T %0d P %0d DC %0d DI %0d SLOT10 %0d: %0d bad reads, %0d lockstep, chip %0d, ideal chip %0d, clash %0d",
		T, P, DC, DI, SLOT10, bad, lockbad, chip.errors, chip0.errors, clash);
	$finish;
end
endmodule
