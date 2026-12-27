// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram2_a5.sv on a strict chip at pin level (tb/de25/coco3_sdram.sh), with its two clients as the core has
// them: rtl/coco_mem_fetch.sv itself, and the CPU's slot loop of rtl/coco3fpga.sv written out here (coco3_sdram.sh
// compares the gate's lines). CYCLES is the CPU cycles of the measured lines, for the comparison with upstream's schedule.
`timescale 1ps/1ps
module coco3_sdram_tb;
parameter integer T = 8730, P = 6000;                // CLK_114's period (even: see clk57); SDRAM_CLK's phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less CLK_114's; pin to register
parameter integer SPEED = 13, HIT = 0, WR = 20, LINES = 60, SEED = 1;   // SWITCH_L; percent cache hits and writes

reg clk = 0; always #(T/2) clk = ~clk;
reg clk57 = 0; always @(posedge clk) clk57 = ~clk57; // in phase: both edges of clk_sys are rising edges of CLK_114
reg sdclk = 0; always @(clk) sdclk <= #(P + DC) clk;
reg init = 1, RESET_N = 0;

// ---- the slot loop: CLK, SWITCH_L, hold, end_hold, the request and data_ready, as rtl/coco3fpga.sv has them
reg   [5:0] CLK = 0;
wire  [3:0] SWITCH_L = SPEED;
reg         hold = 0, end_hold = 0, clear_data_ready = 1, data_ready = 0;
reg         creq = 0, crnw = 1;
reg  [24:0] caddr = 0;
reg   [7:0] cdin = 0;
wire        cack, crdy, vreq, vack, vrdy, busy;
wire [24:0] vaddr;
wire [15:0] dout;
reg  [15:0] hold_data;
wire slot_end = (CLK == 6'h05 && SWITCH_L == 4'b1101) || (CLK == 6'h07 && SWITCH_L == 4'b1011) ||
				(CLK == 6'h0F && SWITCH_L == 4'b1001) || (CLK == 6'h13 && SWITCH_L == 4'b0111) ||
				(CLK == 6'h1F && SWITCH_L == 4'b0101) || (CLK == 6'h3F);
wire sdram_cpu_soon = (CLK == 6'h00) ? !(hold | end_hold) : slot_end;
// the slot's last clock, as the core's case over CLK has it: not the gate's business
wire last = (SPEED == 13 && CLK == 6'h05) || (SPEED == 11 && CLK == 6'h07) || (SPEED == 9 && CLK == 6'h0F) ||
			(SPEED == 7 && CLK == 6'h13) || (SPEED == 5 && CLK == 6'h1F) || CLK == 6'h3F;

always @(posedge clk or posedge clear_data_ready)
	if (clear_data_ready) data_ready <= 0;
	else if (crdy) begin hold_data <= dout; data_ready <= 1; end

integer seed = SEED, lseed = SEED + 1000, cyc = 0, ncr = 0, ncw = 0, bad = 0;
reg   [7:0] shadow [0:65535];                        // the CPU's own bytes, from 1 MB on; the picture is below them
reg [65535:0] known = 0;
reg  [15:0] ca;
always @(negedge clk57 or negedge RESET_N)
	if (!RESET_N) begin CLK <= 0; hold <= 0; end_hold <= 0; clear_data_ready <= 1; creq <= 0; end
	else begin
		clear_data_ready <= 0;
		if (hold && data_ready) begin
			hold <= 0; end_hold <= 1; clear_data_ready <= 1; cyc = cyc + 1;
			if (crnw) begin
				ncr = ncr + 1;
				if (hold_data[8*caddr[0] +: 8] !== shadow[caddr[15:0]] && known[caddr[15:0]]) begin
					bad = bad + 1;
					if (bad < 6) $display("CPU %h: %h, wanted %h, %0t ps", caddr, hold_data[8*caddr[0] +: 8], shadow[caddr[15:0]], $time);
				end
			end else ncw = ncw + 1;
		end
		if (end_hold) end_hold <= 0;
		if (cack) creq <= 0;
		if (CLK == 0) begin
			CLK <= 1;
			if (!(hold | end_hold)) begin
				if ($unsigned($random(seed)) % 100 < HIT) begin end_hold <= 1; cyc = cyc + 1; end
				else begin
					ca = $unsigned($random(seed)) % 8 == 0 ? $random(seed) : caddr[15:0] + 1'd1;
					caddr <= {9'h010, ca};
					hold <= 1; creq <= 1;
					if ($unsigned($random(seed)) % 100 < WR) begin
						crnw <= 0; cdin <= $random(seed);
					end else crnw <= 1;
				end
			end
		end else CLK <= last ? 6'd0 : CLK + 1'd1;
	end
// a write is known from the clock in which its request is up
always @(posedge clk57) if (creq && !crnw) begin shadow[caddr[15:0]] = cdin; known[caddr[15:0]] = 1; end

// ---- the line fetch: HBORDER as in a line of 7296 CLK_114 clocks, a start address and an offset that move
reg         HBORDER = 0;
reg   [6:0] offset = 0;
reg  [24:0] row = 25'h0001000;
wire  [8:0] badd; wire [15:0] bdat; wire bwe;
reg  [15:0] buffer [0:511];
coco_mem_fetch fetch(.fast_clk(clk), .RESET_N(RESET_N), .SDRAM_VID_REQ(vreq), .SDRAM_VID_ADDR(vaddr), .SDRAM_VID_ACK(vack),
	.SDRAM_VID_READY(vrdy), .SDRAM_DOUT(dout), .BUFF_ADD(badd), .BUFF_DATA_O(bdat), .BUFFER_WRITE(bwe),
	.RAM_ADDRESS(row), .HBORDER(HBORDER), .HOR_OFFSET(offset), .COCO1(1'b0), .HRES(4'b1000), .CT_320_160(1'b1));
always @(posedge clk) if (bwe) buffer[badd] <= bdat;
integer vlast = 0, vworst = 0, vt = 0, nbw = 0;
always @(posedge clk) begin
	vt <= vt + 1;
	if (bwe) begin nbw <= nbw + 1; vlast <= vt; end
end

wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, CKE;
sdram_32r8w dut(.init(init), .clk(clk), .SDRAM_DQ(dqf), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA),
	.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(CKE),
	.cpu_soon(sdram_cpu_soon),
	.sdram_cpu_addr(caddr), .sdram_dout(dout), .sdram_cpu_din(cdin), .sdram_cpu_req(creq), .sdram_cpu_rnw(crnw),
	.sdram_cpu_ack(cack), .sdram_cpu_ready(crdy), .sdram_vid_addr(vaddr), .sdram_vid_req(vreq), .sdram_vid_ack(vack),
	.sdram_vid_ready(vrdy), .sdram_busy(busy));

// ---- the pins, delayed to and from the chip
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
coco3_sdram_model chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p), .we_n(nWE_p), .ba(BA_p),
	.a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

integer l, i, c0 = 0, c1, n0, t0, vbad = 0;
reg [21:0] wa;
initial begin
	#(T * 20 + 3) init = 0;
	repeat (30000) @(posedge clk);                    // the core holds the CPU 143 ms and more
	@(posedge clk57) #1 RESET_N = 1;
	for (l = 0; l < LINES + 2; l = l + 1) begin
		@(posedge clk) #1;
		HBORDER = 0;
		if (l == 2) c0 = cyc;
		repeat (300) @(posedge clk); #1;              // HOR_OFFSET is taken while HBORDER is low
		row = {3'd0, 21'($unsigned($random(lseed)) % 60000), 1'b0}; offset = $random(lseed);
		repeat (300) @(posedge clk); #1;
		HBORDER = 1; t0 = vt; n0 = nbw;
		repeat (6695) @(posedge clk); #1;
		if (l >= 2) begin
			if (nbw - n0 < 320) begin vbad = vbad + 1; $display("line %0d: %0d words fetched", l, nbw - n0); end
			if (vlast - t0 > vworst) vworst = vlast - t0;
			// the fetch adds the offset modulo 512 words
			for (i = 0; i < 320; i = i + 1) begin
				wa = row[22:1] + ((offset + i) & 511);
				if (buffer[i] !== chip.fill(wa)) begin
					vbad = vbad + 1; if (vbad < 6) $display("VIDEO line %0d word %0d: %h, wanted %h", l, i, buffer[i], chip.fill(wa));
				end
			end
		end
	end
	c1 = cyc;
	// a reset held while the chip is refreshed, then reads of what was written before it
	@(posedge clk57); while (hold) @(posedge clk57);
	#1 RESET_N = 0;
	repeat (20000) @(posedge clk);
	@(posedge clk57) #1 RESET_N = 1;
	repeat (12000) @(posedge clk);
	if (cyc - c1 < 100) begin bad = bad + 1; $display("CPU: %0d cycles after the second reset", cyc - c1); end
	$display("CYCLES %0d", c1 - c0);
	if (bad == 0 && vbad == 0 && chip.errors == 0 && clash == 0 && vworst < 4800 && ncr > LINES && ncw > LINES)
		$display("PASS P %0d DC %0d DI %0d speed %0d hits %0d: %0d reads, %0d writes, last fetch at %0d clocks, longest refresh gap %0d ns",
			P, DC, DI, SPEED, HIT, ncr, ncw, vworst, chip.worst / 1000);
	else $display("FAIL P %0d DC %0d DI %0d speed %0d hits %0d: CPU %0d, video %0d, chip %0d, clash %0d, last fetch at %0d",
		P, DC, DI, SPEED, HIT, bad, vbad, chip.errors, clash, vworst);
	$finish;
end
endmodule
