// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/coco3fpga.sv, the whole machine but for the SDRAM controller and the MiSTer side, running a program of our own
// (coco3_lock_rom.py). coco3_lock.sh builds it twice, with and without MISTER_DE25, and compares what they print:
// sums of every output and of the CPU's bus, looked at before each edge of clk_sys. T lines hold the sums, C lines what
// happened, for the check that the run did something, P lines where the CPU is. +trace=N prints the values themselves in the Nth block.
`timescale 1ns/1ps
module coco3_lock_tb;
integer blocks = 200, seed = 1, trace = -1;
string  rom;
reg [7:0] romd [0:32767];

// all clocks from one, in phase; CLK_14 as the port's divider has it, so that both read it alike
reg clk114 = 0, clk57 = 0, clk14 = 0, clk50 = 0; reg [1:0] d14 = 0;
always #4 clk114 = ~clk114;
always @(posedge clk114) clk57 = ~clk57;
always @(posedge clk57) begin d14 <= d14 + 1'b1; clk14 <= (d14 == 2'd1 || d14 == 2'd2); end
always #9.2 clk50 = ~clk50;

function automatic [31:0] mix(input [31:0] x);
	mix = x * 32'h9E3779B1; mix = mix ^ (mix >> 15); mix = mix * 32'h85EBCA77; mix = mix ^ (mix >> 13);
endfunction

reg reset_n = 0, ps2c = 1, ps2d = 1, dbg = 0, amw = 0, rs_in = 1, casd = 0;
reg [24:0] mouse = 0; reg [15:0] j1 = 0, j2 = 0, ja1 = 16'h8080, ja2 = 16'h8080; reg [3:0] psw = 4'hF; reg [9:0] sw = 10'h006;
reg [7:0] iod = 0; reg [24:0] ioa = 0; reg iodl = 0, iow = 0; reg [15:0] ioi = 0;
reg [6:0] mounted = 0, ack = 0; reg [63:0] isize = 0; reg [8:0] sba = 0; reg [7:0] sbd = 0; reg sbw = 0;
reg [2:0] turbo = 0; reg fturbo = 0, dpad = 0, swapmj = 0; reg [1:0] automode = 0; reg [64:0] rtc = 0;
wire [7:0] R, G, B, sdin [7], cdin; wire HS, VS, HB, VB, PC, TXD, RTS, DTR, Q2, relay, creq, crnw, vreq, amwack;
wire [15:0] SL, SR; wire [31:0] lba [7]; wire [5:0] cnt [7]; wire [6:0] srd, swr, probe; wire [24:0] ca, va; wire [2:0] atb;
wire [7:0] gpio;
reg [15:0] dout = 0; reg cack = 0, crdy = 0, vack = 0, vrdy = 0;

coco3fpga dut(.CLK_50M(clk50), .CLK_114(clk114), .CLK_57(clk57), .CLK_28(1'b0), .CLK_14(clk14), .COCO_RESET_N(reset_n),
	.RED_O(R), .GREEN_O(G), .BLUE_O(B), .H_SYNC(HS), .V_SYNC(VS), .PIX_CLK(PC), .HBLANK(HB), .VBLANK(VB), .ps2_clk(ps2c), .ps2_data(ps2d),
	.ps2_mouse(mouse), .Display_Debug(dbg), .UART_TXD(TXD), .UART_RXD(rs_in), .UART_RTS(RTS), .UART_CTS(1'b1), .UART_DTR(DTR), .UART_DSR(1'b1),
	.SOUND_LEFT(SL), .SOUND_RIGHT(SR), .P_SWITCH(psw), .joy1(j1), .joy2(j2), .joya1(ja1), .joya2(ja2), .joy_use_dpad(dpad), .SWAP_M_J(swapmj),
	.SWITCH(sw), .ioctl_data(iod), .ioctl_addr(ioa), .ioctl_download(iodl), .ioctl_wr(iow), .ioctl_index(ioi), .sdram_sz(16'd3),
	.img_mounted(mounted), .img_readonly(1'b0), .img_size(isize), .sd_lba(lba), .sd_blk_cnt(cnt), .sd_rd(srd), .sd_wr(swr), .sd_ack(ack),
	.sd_buff_addr(sba), .sd_buff_dout(sbd), .sd_buff_din(sdin), .sd_buff_wr(sbw), .GPIO(gpio), .EE_N(1'b1), .PHASE(1'b0), .PROBE_O(probe),
	.PROBE_I(7'h7F), .clk_Q_out(Q2), .cas_relay(relay), .casdout(casd), .sdram_cpu_addr(ca), .sdram_dout(dout), .sdram_cpu_din(cdin),
	.sdram_cpu_req(creq), .sdram_cpu_rnw(crnw), .sdram_cpu_ack(cack), .sdram_cpu_ready(crdy), .sdram_vid_addr(va), .sdram_vid_req(vreq),
	.sdram_vid_ack(vack), .sdram_vid_ready(vrdy), .sdram_busy(1'b0),
`ifdef MISTER_DE25
	.sdram_cpu_soon(),
`endif
	.AMW_Trigger(amw), .AMW_ACK(amwack), .RTC(rtc), .F_Turbo(fturbo), .turbo_speed(turbo), .assigned_turbo_speed(atb), .Mem_Size(3'd2),
	.AUTO_MODE(automode), .Config_Data(72'h313233343536373839));

// ---- the memory: 2 MB, one access in 8 clocks, the CPU first; both builds see the same answer at the same clock
reg [15:0] mem [0:(1<<20)-1]; reg [3:0] ms = 0; reg isv = 0, rd = 0; reg [24:0] ma = 0; reg [7:0] md = 0;
integer i, ncr = 0, ncw = 0, nvr = 0;
always @(posedge clk114) begin
	crdy <= 0; vrdy <= 0;
	if (!creq) cack <= 0;
	if (!vreq) vack <= 0;
	if (ms != 0) ms <= ms + 1'b1;
	case (ms)
	0: if (creq && !cack) begin ms <= 1; isv <= 0; ma <= ca; md <= cdin; rd <= crnw; end
	   else if (vreq && !vack) begin ms <= 1; isv <= 1; ma <= va; rd <= 1; end
	3: begin
		if (isv) vack <= 1; else cack <= 1;
		if (!rd) begin
			crdy <= 1; ncw <= ncw + 1;
			if (ma[0]) mem[ma[20:1]][15:8] <= md; else mem[ma[20:1]][7:0] <= md;
		end
	end
	7: if (rd) begin
		dout <= mem[ma[20:1]]; crdy <= !isv; vrdy <= isv;
		if (isv) nvr <= nvr + 1; else ncr <= ncr + 1;
		if (!isv) ms <= 0;
	end else ms <= 0;
	8: begin dout <= mem[{ma[20:2], ~ma[1]}]; vrdy <= 1; ms <= 0; end
	default: ;
	endcase
end

// ---- sums: a rotating one for each group, over the values before every edge of clk_sys
localparam N = 6;
reg [63:0] sum [0:N-1]; reg [63:0] v [0:N-1]; string nm [0:N-1];
integer ck = 0, blk = 0, npix = 0, nkey = 0, nsnd = 0, nnmi = 0, nirq = 0, nfirq = 0, nvs = 0, nsdr = 0, nsdw = 0, nhalt = 0, ncyc = 0; reg [255:0] seen = 0;
reg vs_d = 0, nmi_d = 0, irq_d = 1, firq_d = 1; reg [15:0] sl_d = 0; reg [72:0] key_d = 0;
always @(clk57) begin #3.5;
	v[0] = {R, G, B, HS, VS, HB, VB, PC};
	v[1] = {SL, SR, relay, TXD, RTS, DTR, probe, atb, amwack, Q2};
	v[2] = {creq, creq ? {crnw, ca, cdin} : 34'd0, vreq, vreq ? va : 25'd0};
	v[3] = {srd, swr, |srd || |swr ? lba[0] ^ {lba[1][15:0], lba[1][31:16]} ^ (lba[2] << 3) ^ (lba[3] << 7) ^ (lba[4] << 11) ^ (lba[5] << 13) ^ (lba[6] << 17) : 32'd0};
	v[4] = {dut.ADDRESS, dut.RW_N, dut.RW_N ? 8'd0 : dut.DATA_OUT, dut.cpu_cycle_ena, dut.cpu_cycle_ena && dut.RW_N ? dut.DATA_IN : 8'd0, dut.CPU_IRQ_N, dut.CPU_FIRQ_N, dut.HALT, dut.NMI_09};
	v[5] = |ack ? {sdin[0], sdin[1], sdin[2], sdin[3], sdin[4], sdin[5], sdin[6]} : 56'd0;
	for (i = 0; i < N; i = i + 1) begin
		sum[i] = {sum[i][62:0], sum[i][63]} ^ (v[i] * 64'h9E3779B97F4A7C15);
	end
	if (blk == trace) for (i = 0; i < N; i = i + 1) $display("V %0d %0d %h", ck, i, v[i]);
	if (clk57) begin
		if (!HB && !VB && PC) begin seen[{R[7:5], G[7:5], B[7:6]}] = 1; if (R | G | B) npix = npix + 1; end
		if (VS && !vs_d) nvs = nvs + 1; if (SL != sl_d) nsnd = nsnd + 1;
		if (dut.NMI_09 && !nmi_d) nnmi = nnmi + 1; if (!dut.CPU_IRQ_N && irq_d) nirq = nirq + 1; if (!dut.CPU_FIRQ_N && firq_d) nfirq = nfirq + 1;
		if (dut.cpu_cycle_ena) ncyc = ncyc + 1;
		if (dut.HALT) nhalt = nhalt + 1; if (dut.KEY_RCVD != key_d) nkey = nkey + 1;
		vs_d = VS; sl_d = SL; nmi_d = dut.NMI_09; irq_d = dut.CPU_IRQ_N; firq_d = dut.CPU_FIRQ_N; key_d = dut.KEY_RCVD;
		ck = ck + 1;
		if (ck % 65536 == 0) begin
			$display("T %0d %h %h %h %h %h %h", blk, sum[0], sum[1], sum[2], sum[3], sum[4], sum[5]);
			$display("P %0d address %h halt %b hold %b vma %b irq %b firq %b cycles %0d", blk, dut.ADDRESS, dut.HALT, dut.hold, dut.VMA, ~dut.CPU_IRQ_N, ~dut.CPU_FIRQ_N, ncyc);
			blk = blk + 1;
			if (blk == blocks) begin
				$display("C cycles %0d reads %0d writes %0d fetches %0d fields %0d lit %0d colours %0d sound %0d keys %0d nmi %0d irq %0d firq %0d halted %0d blocksread %0d blockswritten %0d nmis %0d",
					ncyc, ncr, ncw, nvr, nvs, npix, $countones(seen), nsnd, nkey, nnmi, nirq, nfirq, nhalt, nsdr, nsdw, {mem[20'h3A040][7:0]});
				$finish;
			end
		end
	end
end

// ---- the drives: blocks of 512 bytes, one slot at a time
integer s, k; reg wr;
initial forever begin
	@(posedge clk57); #1;
	if (|(srd | swr)) begin
		s = 0; while (!(srd[s] | swr[s])) s = s + 1;
		wr = swr[s]; repeat (300) @(posedge clk57); #1 ack[s] = 1;
		if (wr) nsdw = nsdw + 1; else nsdr = nsdr + 1;
		for (k = 0; k < 512; k = k + 1) begin
			sba = k; sbd = mix({lba[s][15:0], s[2:0], k[8:0]}); repeat (2) @(posedge clk57); #1 sbw = !wr;
			@(posedge clk57); #1 sbw = 0; @(posedge clk57); #1;
		end
		repeat (20) @(posedge clk57); #1 ack[s] = 0; repeat (20) @(posedge clk57);
	end
end

// ---- keyboard, mouse, joysticks, switches
integer q; reg [31:0] rn = 0;
function automatic [31:0] rnd(input integer m); rn = rn * 32'd1664525 + 32'd1013904223; rnd = (rn >> 8) % m; endfunction
task automatic ps2(input [7:0] c);
	reg [10:0] f; integer j;
	f = {1'b1, ~^c, c, 1'b0};
	for (j = 0; j < 11; j = j + 1) begin ps2d = f[j]; repeat (1200) @(posedge clk57); #1 ps2c = 0; repeat (1200) @(posedge clk57); #1 ps2c = 1; end
	repeat (3000) @(posedge clk57); #1;
endtask
reg [7:0] keys [0:15] = '{8'h1C, 8'h32, 8'h21, 8'h23, 8'h24, 8'h2B, 8'h34, 8'h33, 8'h16, 8'h1E, 8'h26, 8'h5A, 8'h29, 8'h12, 8'h15, 8'h44};
task automatic load(input [15:0] ix, input integer n, input integer from);
	integer j;
	ioi = ix; iodl = 1; repeat (4) @(posedge clk57); #1;
	for (j = 0; j < n; j = j + 1) begin
		ioa = j; iod = ix == 0 ? romd[j] : mix(j + from); iow = 1; @(posedge clk57); #1 iow = 0; @(posedge clk57); #1;
	end
	iodl = 0; repeat (4) @(posedge clk57); #1;
endtask
initial begin
	if (!$value$plusargs("rom=%s", rom)) $fatal(1, "no +rom");
	void'($value$plusargs("blocks=%d", blocks)); void'($value$plusargs("seed=%d", seed)); void'($value$plusargs("trace=%d", trace));
	$readmemh(rom, romd); rn = seed * 7919;
	for (q = 0; q < (1 << 20); q = q + 1) mem[q] = mix(q);
	for (q = 0; q < N; q = q + 1) sum[q] = 0;
	dbg = seed[0]; turbo = 2 + seed % 5; fturbo = seed % 3 != 0; sw[5] = seed[2]; sw[7:6] = seed % 3; dpad = seed[0]; swapmj = seed[1]; automode = seed % 3;
	repeat (40) @(posedge clk57); #1;
	load(16'h0000, 32768, 0); load(16'h0040, 8192, 1); load(16'h0003, 4096, 2); load(16'h0001, 16384, 3);
	rtc = {1'b1, 64'h0004_2612_2414_3759}; repeat (50) @(posedge clk57); #1;
	for (q = 0; q < 6; q = q + 1) begin isize = q < 2 ? 64'd4194304 : 64'd161280; mounted[q] = 1; repeat (30) @(posedge clk57); #1 mounted[q] = 0; repeat (30) @(posedge clk57); #1; end
	reset_n = 1;
	forever begin
		q = rnd(16);
		ps2(keys[q]); if (rnd(4) != 0) begin ps2(8'hF0); ps2(keys[q]); end
		mouse = {~mouse[24], 24'(rnd(1 << 24))}; j1 = rnd(65536); j2 = rnd(65536); ja1 = rnd(65536); ja2 = rnd(65536); psw = rnd(16); rs_in = rnd(2); casd = rnd(2);
		if (rnd(30) == 0) begin amw = 1; repeat (400) @(posedge clk57); #1 amw = 0; end
	end
end
endmodule
