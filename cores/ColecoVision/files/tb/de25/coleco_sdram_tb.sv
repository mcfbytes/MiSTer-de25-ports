// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv on a strict chip at pin level (tb/de25/coleco_sdram.sh). A download through a model of the OCRAM
// lane (sys/lw_lane.sv's word timing, hps_io's ioctl registers, ColecoVision.sv's ioctl_wait), then CPU-shaped reads:
// the byte must be right at the edge where the Z80 takes it (de25/NOTES.md, "SDRAM"), refresh in the way or not.
`timescale 1ps/1ps
module coleco_sdram_tb;
parameter integer T = 23438, P = 19400;              // clk_sys period; SDRAM clock phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk_sys's; pin to register
parameter integer GAP = 5, NOWAIT = 0, N = 6000, NDL = 6000, SEED = 1, T_AC = 6000;

reg clk = 0; always #(T/2) clk = ~clk;
reg sdclk = 0; always @(clk) sdclk <= #(P + DC) clk;

reg         init = 1, rd = 0;
reg  [24:0] cpu_a = 0;
reg         dl = 0;                                   // ioctl_download
reg         iow = 0, wr = 0, strobe = 0;
reg  [24:0] ioa = 25'h1ffffff;
reg   [7:0] iod = 0, lane_d = 0;
wire [15:0] dout; wire ready;
wire        lwait = dl & ~ready & (NOWAIT == 0);

wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, CKE;
sdram dut(.init(init), .clk(clk), .SDRAM_DQ(dqf), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA),
	.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(CKE), .wtbt(2'b00),
	.addr(dl ? ioa : cpu_a), .dout(dout), .din({8'd0, iod}), .we(iow), .rd(rd), .ready(ready));

// the pins, delayed to and from the chip
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
// 8192 rows in 64 ms is 7.8 us on average; one interval may stretch by an access
coleco_sdram_model #(.T_AC(T_AC), .REF_GAP(8600000)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p),
	.we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

// ---- the lane: a strobe every GAP + 2 clocks, held while ioctl_wait is high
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

// ---- the CPU: rd rises before edge 0; `page` changes the address between edges 0 and 1, as a MegaCart bank switch does
integer i, k, n = 0, bad = 0, late = 0, lat, worst = 0, seed = SEED, r0;
task automatic get(input [24:0] ad, input integer take, input integer high, input integer low, input page); begin
	@(posedge clk); #1; cpu_a = page ? ad ^ 25'h8000 : ad; rd = 1;
	lat = -1;
	for (k = 0; k < high; k = k + 1) begin
		@(posedge clk);
		if (k == take) begin
			n = n + 1;
			if (!ready) late = late + 1;
			if (dout[7:0] !== rom(ad)) begin
				bad = bad + 1;
				if (bad < 5) $display("READ %h at edge %0d: %h, wanted %h, %0t ps", ad, take, dout[7:0], rom(ad), $time);
			end
		end
		#1;
		if (k == 0) cpu_a = ad;
		if (ready && lat < 0 && k > 0) lat = k;
	end
	if (lat > worst) worst = lat;
	rd = 0;
	repeat (low - 1) @(posedge clk);
end endtask
reg [24:0] pc;
initial begin
	#(T * 20 + 3) init = 0;
	dl = 1; go = 1;                                   // the first byte is sent during the start-up
	wait (sent == NDL); repeat (60) @(posedge clk);
	r0 = chip.writes; dl = 0; go = 0;
	if (r0 != NDL) begin bad = bad + 1; $display("the download wrote %0d bytes of %0d", r0, NDL); end
	pc = 0;
	for (i = 0; i < NDL; i = i + 1) get(i, 23, 28, 8, 0);
	for (i = 0; i < N; i = i + 1) begin
		pc = $unsigned($random(seed)) % 8 == 0 ? $unsigned($random(seed)) % NDL : (pc + 1) % NDL;
		case ($unsigned($random(seed)) % 8)
			0, 1: get(pc, 23, 28, 8, 0);              // data read
			2:    get(pc, 19, 24, 12, 0);             // the opcode after DD CB / FD CB
			3:    get(pc, 23, 28, 8, 1);
			default: get(pc, 31, 32, 16, 0);          // opcode fetch with the console's wait state
		endcase
		if ($unsigned($random(seed)) % 32 == 0) repeat ($unsigned($random(seed)) % 3000) @(posedge clk);
	end
	if (bad == 0 && late == 0 && chip.errors == 0 && clash == 0 && worst <= 16 && n == N + NDL)
		$display("PASS P %0d DC %0d DI %0d GAP %0d: %0d reads, worst ready after edge %0d, longest refresh gap %0d ns",
			P, DC, DI, GAP, n, worst, chip.worst / 1000);
	else $display("FAIL P %0d DC %0d DI %0d GAP %0d: %0d bad, %0d late, chip %0d, clash %0d, worst edge %0d",
		P, DC, DI, GAP, bad, late, chip.errors, clash, worst);
	$finish;
end
endmodule
