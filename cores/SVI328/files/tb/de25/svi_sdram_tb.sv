// SPDX-License-Identifier: GPL-3.0-or-later
// de25/rtl/sdram_a5.sv behind rtl/svi_sdram_arb.sv on a strict chip at pin level (tb/de25/svi_sdram.sh). Downloads through a
// model of the OCRAM lane (sys/lw_lane.sv's word timing, hps_io's ioctl registers, Svi328.sv's ioctl_wait and address
// mux), then a tape player and a megaROM prefetch reading at once, then tape downloads that start inside a prefetch read.
`timescale 1ps/1ps
module svi_sdram_tb;
parameter integer T = 23280, P = 19400;              // clk_sys period; SDRAM clock phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk_sys's; pin to register
parameter integer GAP = 5, NOWAIT = 0, OLDMUX = 0, N = 6000, NDL = 6000, HITS = 300, SEED = 1, T_AC = 6000;

reg clk = 0; always #(T/2) clk = ~clk;
reg sdclk = 0; always @(clk) sdclk <= #(P + DC) clk;

reg         init = 1;
reg         dl = 0, cart = 0;                         // ioctl_download, the cartridge's index
reg         iow = 0, wr = 0, strobe = 0;
reg  [24:0] ioa = 25'h1ffffff;
reg   [7:0] iod = 0, lane_d = 0;
wire [15:0] dout; wire ready;
wire        lwait = ~ready & (NOWAIT == 0);           // ioctl_wait

// ---- Svi328.sv's glue: the arbiter, and the address mux that leaves a read on its way alone
reg         cas_rd = 0, mr_req = 0;
reg  [24:0] cas_addr = 0, mr_addr = 25'h1000000;
wire  [7:0] cas_data, mr_data;
wire        cas_ready, mr_ack, sdr_rd;
wire [24:0] sdr_addr;
reg         sdr_rd_busy = 0;
always @(posedge clk) sdr_rd_busy <= sdr_rd | (sdr_rd_busy & ~ready);
wire        dl_a = OLDMUX ? dl : dl & ~(sdr_rd | sdr_rd_busy);
wire [24:0] addr = dl_a ? (cart ? {1'b1, 4'd0, ioa[19:0]} : ioa) : sdr_addr;
svi_sdram_arb arb(.clk(clk), .hold(dl), .cas_rd(cas_rd), .cas_addr(cas_addr), .cas_data(cas_data), .cas_ready(cas_ready),
	.mr_req(mr_req), .mr_addr(mr_addr), .mr_ack(mr_ack), .mr_data(mr_data), .rd(sdr_rd), .addr(sdr_addr), .dout(dout[7:0]), .ready(ready));

wire [15:0] dqf; wire [12:0] A; wire [1:0] BA; wire DQML, DQMH, nCS, nWE, nRAS, nCAS, CKE;
sdram dut(.init(init), .clk(clk), .SDRAM_DQ(dqf), .SDRAM_A(A), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_BA(BA),
	.SDRAM_nCS(nCS), .SDRAM_nWE(nWE), .SDRAM_nRAS(nRAS), .SDRAM_nCAS(nCAS), .SDRAM_CKE(CKE), .wtbt(2'b00),
	.addr(addr), .dout(dout), .din({8'd0, iod}), .we(iow), .rd(sdr_rd), .ready(ready));

// ---- the pins, delayed to and from the chip
reg [12:0] A_p; reg [1:0] BA_p, DQM_p; reg nCS_p = 1, nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p;
always @(A, BA, nCS, nWE, nRAS, nCAS, DQMH, DQML) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) {DQMH, DQML}; {nCS_p, nWE_p, nRAS_p, nCAS_p} <= #(DO) {nCS, nWE, nRAS, nCAS};
end
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
// 8192 rows in 64 ms is 7.8 us on average; one interval may stretch by an access
svi_sdram_model #(.T_AC(T_AC), .REF_GAP(8600000)) chip(.clk(sdclk), .cs_n(nCS_p), .ras_n(nRAS_p), .cas_n(nCAS_p),
	.we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

// ---- the lane: a strobe every GAP + 2 clocks, held while ioctl_wait is high. `gen` makes each tape image differ
reg   [7:0] gen = 0;
function [7:0] rom(input [24:0] a); rom = a[7:0] * 8'd7 + a[15:8] * 8'd13 + a[19:16] * 8'd29 + (a[24] ? 8'hc3 : 8'h5a ^ gen); endfunction
localparam [1:0] L_IDLE = 0, L_STB = 1, L_ACK = 2, L_NEXT = 3;
reg   [1:0] ps = L_IDLE;
reg   [2:0] cnt = 0;
reg         go = 0;
integer     sent = 0, len = 0;
always @(posedge clk) begin
	case (ps)
		L_IDLE: begin strobe <= 0; if (go && sent < len) ps <= L_STB; end
		L_STB:  begin strobe <= 1; cnt <= 0; lane_d <= rom({cart, sent[23:0]}); sent <= sent + 1; ps <= L_ACK; end
		L_ACK:  begin strobe <= 0; if (lwait) cnt <= 0; else if (cnt == GAP - 1) ps <= L_NEXT; else cnt <= cnt + 1'd1; end
		L_NEXT: ps <= sent < len ? L_STB : L_IDLE;
	endcase
	wr <= strobe;
	if (strobe) begin ioa <= ioa + 1'd1; iod <= lane_d; end
	iow <= wr;
end
integer bad = 0, w0;
task automatic download(input c, input integer n); begin
	@(posedge clk); #1;
	dl = 1; cart = c; sent = 0; len = n; ioa = 25'h1ffffff; w0 = chip.writes;
	repeat (45) @(posedge clk);                       // the first word comes a link transfer later, 1 us at least
	#1 go = 1;
	wait (sent == n); repeat (60) @(posedge clk);
	#1 go = 0; dl = 0;
	if (chip.writes - w0 != n) begin bad = bad + 1; $display("the download wrote %0d bytes of %0d", chip.writes - w0, n); end
end endtask

// ---- the readers: the tape player's handshake (cassette.v steps every second clock), and svi_megarom's prefetch
integer ntape = 0, nmega = 0, lat, worst = 0, seed = SEED, tcyc = 0, mlat = 0, mworst = 0;
task automatic tape(input [24:0] a); begin
	@(posedge clk); #1 cas_addr = a;
	repeat (2) @(posedge clk); #1 cas_rd = 1;
	lat = 0;
	repeat (2) begin @(posedge clk); lat = lat + 1; end
	#1 cas_rd = 0;
	while (!cas_ready) begin @(posedge clk); #1 lat = lat + 1; end
	repeat (2) @(posedge clk);
	if (lat > worst) worst = lat;
	ntape = ntape + 1;
	if (cas_data !== rom(a)) begin
		bad = bad + 1; if (bad < 6) $display("TAPE %h: %h, wanted %h, %0t ps", a, cas_data, rom(a), $time);
	end
end endtask
always @(posedge clk) begin
	mlat <= mr_req && !mr_ack && !dl ? mlat + 1 : 0;
	if (mlat > mworst) mworst <= mlat;
	if (mr_ack) begin
		nmega <= nmega + 1;
		if (mr_data !== rom(mr_addr)) begin
			bad = bad + 1; if (bad < 6) $display("MEGA %h: %h, wanted %h, %0t ps", mr_addr, mr_data, rom(mr_addr), $time);
		end
		mr_addr <= mr_addr[13:0] == NDL - 1 ? 25'h1000000 : mr_addr + 1'd1;
	end
end

integer i, n0;
reg [24:0] pc;
initial begin
	#(T * 20 + 3) init = 0;
	download(0, NDL);                                 // the first bytes wait for the start-up
	download(1, NDL);
	for (i = 0; i < NDL; i = i + 1) tape(i);
	#1 mr_req = 1;                                    // both at once
	pc = 0;
	for (i = 0; i < N; i = i + 1) begin
		pc = $unsigned($random(seed)) % 8 == 0 ? $unsigned($random(seed)) % NDL : (pc + 1) % NDL;
		tape(pc);
		if ($unsigned($random(seed)) % 32 == 0) begin // an idle controller must refresh by itself
			#1 mr_req = 0; repeat ($unsigned($random(seed)) % 3000) @(posedge clk);
			#1 mr_req = 1;
		end
	end
	n0 = nmega;
	for (i = 0; i < HITS; i = i + 1) begin            // a new tape while a page is being fetched
		repeat ($unsigned($random(seed)) % 64) @(posedge clk);
		gen = i + 1; download(0, 8);
		tape(i % 8);
	end
	if (bad == 0 && chip.errors == 0 && clash == 0 && worst <= 64 && mworst <= 64 && ntape == NDL + N + HITS && nmega > n0 + HITS / 2)
		$display("PASS P %0d DC %0d DI %0d GAP %0d: %0d tape and %0d page reads, longest waits %0d and %0d clocks, longest refresh gap %0d ns",
			P, DC, DI, GAP, ntape, nmega, worst, mworst, chip.worst / 1000);
	else $display("FAIL P %0d DC %0d DI %0d GAP %0d: %0d bad, chip %0d, clash %0d, waits %0d %0d, reads %0d %0d",
		P, DC, DI, GAP, bad, chip.errors, clash, worst, mworst, ntape, nmega);
	$finish;
end
endmodule
