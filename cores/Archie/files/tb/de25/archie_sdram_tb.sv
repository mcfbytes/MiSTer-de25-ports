// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/archie_sdram.sh: rtl/sdram.v on a strict chip at pin level (archie_strict_tb), and in lockstep with upstream's
// text (archie_eq_tb). The master makes MEMC's cycles: a read takes four acks from any word of its line, a write one.
`timescale 1ps/1ps
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "",
	oe_reg = "", power_up_high = "", width = 1)
(input [width-1:0] datain_h, datain_l, input outclock, output [width-1:0] dataout, input aclr, aset, oe, outclocken, sclr, sset);
assign dataout = outclock ? datain_h : datain_l;
endmodule

// clk_sys is every third edge of clk_mem, in one time step, as from one PLL. dq_i: the pins as the controller sees them
module archie_clocks(output reg clk_mem, output reg clk_sys);
parameter integer H = 3968;
integer ph = 0;
initial begin
	clk_mem = 0; clk_sys = 0;
	forever begin
		#(H) if (ph == 0) clk_sys = 1; clk_mem = 1;
		#(H) if (ph == 1) clk_sys = 0; clk_mem = 0;
		ph = (ph == 2) ? 0 : ph + 1;
	end
end
endmodule

module archie_strict_tb;
parameter integer P = 3968;                          // SDRAM_CLK's phase
parameter integer DO = 3000, DC = 3300, DI = 1500;   // register to pin; SDRAM clock path less clk_mem's; pin to register
parameter integer GAP = 5, SEED = 1, NOPS = 20000, NDL = 2048;
wire clk_mem, clk_sys;
archie_clocks c(.clk_mem(clk_mem), .clk_sys(clk_sys));
reg sdclk = 0; always @(clk_mem) sdclk <= #(P + DC) clk_mem;
initial begin #5000 sdclk = 1; #1000 sdclk = 0; end   // one edge ahead of the core's first: the pins' power-up level counts

// ---- names the core's text uses
reg         pll_ready = 0;
reg         ioctl_download = 0, ioctl_wr = 0, ioctl_wait = 0, loader_stb = 0, old_dl = 0;
reg   [7:0] ioctl_index = 0;
reg  [24:0] ioctl_addr = 0;
reg  [15:0] ioctl_dout = 0;
wire        riscos_dl, lane_wait;
wire        ram_ack, ram_stb, ram_cyc, ram_we, core_ack_in;
wire  [3:0] ram_sel;
wire [25:2] ram_address;
wire [31:0] ram_data_in, core_data_in;
reg         core_stb_out = 0, core_we_o = 0;
wire        core_cyc_out = core_stb_out;
reg  [23:2] core_address_out = 0;
reg  [31:0] core_data_out = 0;
reg   [3:0] core_sel_o = 0;
wire        ram_ready;
`include "loader.vh"

wire [15:0] dqf; wire [12:0] A; wire [1:0] BA, DQM; wire nWE, nRAS, nCAS;
sdram dut(.sd_clk(clk_mem), .sd_clk_ph(clk_mem), .sd_rst(~pll_ready), .sd_cke(), .sd_dq(dqf), .sd_addr(A), .sd_dqm(DQM), .sd_ba(BA),
	.sd_cs_n(), .sd_we_n(nWE), .sd_ras_n(nRAS), .sd_cas_n(nCAS), .sd_ready(ram_ready), .sd_clk_out(),
	.wb_clk(clk_sys), .wb_dat_i(ram_data_in), .wb_dat_o(core_data_in), .wb_ack(ram_ack), .wb_adr(ram_address[23:2]),
	.wb_sel(ram_sel), .wb_cti(3'b010), .wb_stb(ram_stb), .wb_cyc(ram_cyc), .wb_we(ram_we));

// ---- the pins, delayed to and from the chip
reg [12:0] A_p = 0; reg [1:0] BA_p = 0, DQM_p = 0; reg nWE_p = 1, nRAS_p = 1, nCAS_p = 1, oe_p = 0; reg [15:0] o_p = 0;
always @(A, BA, DQM, nWE, nRAS, nCAS) begin
	A_p <= #(DO) A; BA_p <= #(DO) BA; DQM_p <= #(DO) DQM; {nWE_p, nRAS_p, nCAS_p} <= #(DO) {nWE, nRAS, nCAS};
end
initial #1 {nWE_p, nRAS_p, nCAS_p} = {nWE, nRAS, nCAS};   // the power-up level, which makes no event
always @(dut.dq_oe, dut.dq_o) begin oe_p <= #(DO) dut.dq_oe; o_p <= #(DO) dut.dq_o; end
wire [15:0] dqc = oe_p ? o_p : 16'hzzzz;
archie_sdram_model chip(.clk(sdclk), .ras_n(nRAS_p), .cas_n(nCAS_p), .we_n(nWE_p), .ba(BA_p), .a(A_p), .dqm(DQM_p), .dq(dqc));
reg en_f = 0; reg [15:0] d_f = 0;
always @(chip.en, chip.drv) begin en_f <= #(DI) chip.en; d_f <= #(DI) chip.drv; end
assign dqf = en_f ? d_f : 16'hzzzz;
integer clash = 0;
always @(posedge sdclk) if (oe_p && chip.en) clash = clash + 1;

integer bad = 0, seed = SEED, nrd = 0, nwr = 0, lost = 0;
task automatic fail(input string s); begin
	bad = bad + 1; if (bad <= 8) $display("BENCH %s at %0t ps", s, $time);
end endtask

// ---- the machine: two rows in each bank, clear of the ROM and of the memory the loader clears
reg [31:0] shadow [0:2047]; reg known [0:2047];
function [10:0] ix(input [23:2] x); ix = {x[23:22], x[21], x[9:2]}; endfunction
integer i, idle = 0, beat = 0;
initial for (i = 0; i < 2048; i = i + 1) known[i] = 0;
reg  [23:2] at;
reg         go = 0;
wire        core_reset = ~go | ~ram_ready | riscos_dl;
always @(posedge clk_sys) begin
	if (core_reset) begin
		if (core_stb_out) begin lost = lost + 1; if (core_we_o) known[ix(core_address_out)] = 0; end
		core_stb_out <= 0; idle = 12; beat = 0;
	end
	else if (core_stb_out) begin
		if (core_ack_in) begin
			at = {core_address_out[23:4], core_address_out[3:2] + beat[1:0]};
			if (core_we_o) begin
				nwr = nwr + 1;
				for (i = 0; i < 4; i = i + 1) if (core_sel_o[i]) shadow[ix(at)][i*8 +: 8] = core_data_out[i*8 +: 8];
				if (&core_sel_o) known[ix(at)] = 1;
			end
			else if (known[ix(at)] && core_data_in !== shadow[ix(at)]) fail($sformatf("read %h: %h, wanted %h", at, core_data_in, shadow[ix(at)]));
			beat = beat + 1;
			if (core_we_o || beat == 4) begin
				if (!core_we_o) nrd = nrd + 1;
				core_stb_out <= 0; beat = 0;
				idle = ($unsigned($random(seed)) % 8 == 0) ? $unsigned($random(seed)) % 80 : $unsigned($random(seed)) % 4;
			end
		end
	end
	else if (idle > 0) idle = idle - 1;
	else begin
		core_stb_out     <= 1;
		core_we_o        <= $unsigned($random(seed)) % 5 < 2;
		core_address_out <= {2'($random(seed)), ($random(seed) & 1) ? 12'hABC : 12'h100, 8'($unsigned($random(seed)) % 32)};
		core_data_out    <= $random(seed);
		core_sel_o       <= ($unsigned($random(seed)) % 2) ? 4'hF : $random(seed);
	end
end

// ---- the download lane: a strobe GAP + 2 clocks after the last, held while the core waits (as sys/lw_lane.sv)
localparam [1:0] L_IDLE = 0, L_STB = 1, L_ACK = 2, L_NEXT = 3;
reg  [1:0] ps = L_IDLE;
reg        strobe = 0, wr = 0, lane = 0;
integer    cnt = 0, sent = 0;
function [15:0] rom(input integer n); rom = n * 16'd2741 + 16'h1234; endfunction
always @(posedge clk_sys) begin
	case (ps)
		L_IDLE: begin strobe <= 0; if (lane && sent < NDL && !lane_wait) ps <= L_STB; end
		L_STB:  begin strobe <= 1; cnt <= 0; ps <= L_ACK; end
		L_ACK:  begin strobe <= 0; if (lane_wait) cnt <= 0; else if (cnt >= GAP - 1) ps <= L_NEXT; else cnt <= cnt + 1; end
		L_NEXT: ps <= sent < NDL ? L_STB : L_IDLE;
	endcase
	wr <= strobe; ioctl_wr <= wr;
	if (strobe) begin ioctl_addr <= 2 * sent; ioctl_dout <= rom(sent); sent <= sent + 1; end
end

integer n, k;
initial begin
	#(1234 + ($unsigned(SEED) % 97) * 111) pll_ready = 1;
	for (k = 0; k < 3; k = k + 1) begin
		go = 1;
		n = nrd + nwr;
		wait (nrd + nwr >= n + NOPS / 3);
		repeat ($unsigned($random(seed)) % 7) @(posedge clk_sys);
		#1 ioctl_index = 1; ioctl_download = 1;      // in the middle of the machine's traffic
		repeat (8) @(posedge clk_sys);
		#1 sent = 0; lane = 1;
		// the end, as hps_io makes it: not before the last word's GAP clocks without the wait, and the address moves on
		wait (sent == NDL && ps == L_IDLE);
		@(posedge clk_sys); #1 ioctl_addr = ioctl_addr + 2; ioctl_download = 0; lane = 0;
		repeat (64) @(posedge clk_sys);
		// word 0 of the cleared memory may be missed behind a withdrawn request, as on the DE10 (de25/NOTES.md)
		for (n = 2; n < 2048; n = n + 1) if (chip.mem[n] !== 16'd0) begin fail($sformatf("RAM word %0d is not cleared", n)); n = 2048; end
		for (n = 0; n < NDL; n = n + 1) if (chip.mem[(1 << 21) + n] !== rom(n)) begin fail($sformatf("ROM word %0d: %h", n, chip.mem[(1 << 21) + n])); n = NDL; end
		for (n = 0; n < 2048; n = n + 1) chip.mem[n] = chip.pat(n);
		for (n = 0; n < NDL; n = n + 1) chip.mem[(1 << 21) + n] = 16'hDEAD;
	end
	if (bad == 0 && chip.errors == 0 && clash == 0 && nrd > NOPS / 4 && nwr > NOPS / 8)
		$display("PASS P %0d DC %0d DI %0d GAP %0d: %0d reads, %0d writes, %0d withdrawn, %0d refreshes, longest gap %0d ns",
			P, DC, DI, GAP, nrd, nwr, lost, chip.refreshes, chip.worst / 1000);
	else $display("FAIL P %0d DC %0d DI %0d GAP %0d: %0d bad, chip %0d, clash %0d, %0d reads, %0d writes", P, DC, DI, GAP, bad, chip.errors, clash, nrd, nwr);
	$finish;
end
initial begin #(64'd8000000000 + 64'd2000000 * NOPS) $display("FAIL: the bench did not finish"); $finish; end
endmodule

// Upstream's text and this board's with upstream's tRFC and no early refresh: the same commands, write data and acks in
// every clock, whatever the master does.
module archie_eq_tb;
parameter integer SEED = 1, NOPS = 60000;
wire clk_mem, clk_sys;
archie_clocks c(.clk_mem(clk_mem), .clk_sys(clk_sys));
reg         rst = 1, stb = 0, we = 0;
reg  [23:2] adr = 0;
reg  [31:0] d = 0;
reg   [3:0] sel = 0;
wire [15:0] dq0, dq1; wire [12:0] a0, a1; wire [1:0] b0, b1, m0, m1; wire w0, w1, r0, r1, c0, c1, y0, y1, k0, k1; wire [31:0] q0, q1;
sdram_up up(.sd_clk(clk_mem), .sd_rst(rst), .sd_cke(), .sd_dq(dq0), .sd_addr(a0), .sd_dqm(m0), .sd_ba(b0), .sd_cs_n(),
	.sd_we_n(w0), .sd_ras_n(r0), .sd_cas_n(c0), .sd_ready(y0), .sd_clk_out(), .wb_clk(clk_sys), .wb_dat_i(d), .wb_dat_o(q0),
	.wb_ack(k0), .wb_adr(adr), .wb_sel(sel), .wb_cti(3'b010), .wb_stb(stb), .wb_cyc(stb), .wb_we(we));
sdram_eq eq(.sd_clk(clk_mem), .sd_clk_ph(clk_mem), .sd_rst(rst), .sd_cke(), .sd_dq(dq1), .sd_addr(a1), .sd_dqm(m1), .sd_ba(b1), .sd_cs_n(),
	.sd_we_n(w1), .sd_ras_n(r1), .sd_cas_n(c1), .sd_ready(y1), .sd_clk_out(), .wb_clk(clk_sys), .wb_dat_i(d), .wb_dat_o(q1),
	.wb_ack(k1), .wb_adr(adr), .wb_sel(sel), .wb_cti(3'b010), .wb_stb(stb), .wb_cyc(stb), .wb_we(we));
// two chips without pin delays; upstream breaks tRFC and the start-up, so their complaints are not read here
reg ck = 0; always @(clk_mem) ck <= #7000 clk_mem;
archie_sdram_model #(.STRICT_INIT(0)) chip0(.clk(ck), .ras_n(r0), .cas_n(c0), .we_n(w0), .ba(b0), .a(a0), .dqm(m0), .dq(dq0));
archie_sdram_model #(.STRICT_INIT(0)) chip1(.clk(ck), .ras_n(r1), .cas_n(c1), .we_n(w1), .ba(b1), .a(a1), .dqm(m1), .dq(dq1));
integer bad = 0, seed = SEED, ops = 0, cmds = 0, idle = 40, beat = 0;
reg     go = 0, shown = 0;
always @(posedge clk_mem) if (go) begin
	if ({r0, c0, w0} !== {r1, c1, w1}) bad = bad + 1;
	if ({r0, c0, w0} != 3'b111) cmds = cmds + 1;
	if ({r0, c0, w0} == 3'b011 && {a0, b0} !== {a1, b1}) bad = bad + 1;
	if ({r0, c0} == 2'b10 && w0 == 1 && {a0[10:0], b0} !== {a1[10:0], b1}) bad = bad + 1;
	if ({r0, c0, w0} == 3'b100 && {a0[10:0], b0, m0, dq0} !== {a1[10:0], b1, m1, dq1}) bad = bad + 1;
	if (bad > 0 && !shown) $display("BENCH first difference at %0t: %b %h %h / %b %h %h", $time, {r0, c0, w0}, a0, b0, {r1, c1, w1}, a1, b1);
	if (bad > 0) shown = 1;
end
always @(posedge clk_sys) if (go) begin
	if (k0 !== k1 || (k0 && !we && q0 !== q1)) begin bad = bad + 1; if (bad < 4) $display("BENCH ack %b %b data %h %h at %0t", k0, k1, q0, q1, $time); end
	if (stb) begin
		if (k0) begin
			beat = beat + 1;
			if (we || beat == 4) begin stb <= 0; beat = 0; ops = ops + 1; idle = ($unsigned($random(seed)) % 6 == 0) ? $unsigned($random(seed)) % 90 : $unsigned($random(seed)) % 3; end
		end
	end
	else if (idle > 0) idle = idle - 1;
	else begin
		stb <= 1; we <= $unsigned($random(seed)) % 3 == 0; adr <= $random(seed); d <= $random(seed); sel <= $random(seed);
	end
end
initial begin
	#12345 rst = 0;
	wait (y0 === 1 && y1 === 1);
	@(negedge clk_sys) @(negedge clk_mem) begin up.sd_refresh = 0; eq.sd_refresh = 0; end   // their start-ups differ in length
	go = 1;
	wait (ops >= NOPS || bad > 100);
	if (bad == 0 && cmds > NOPS) $display("PASS lockstep: %0d accesses, %0d commands", ops, cmds);
	else $display("FAIL lockstep: %0d differences in %0d accesses", bad, ops);
	$finish;
end
initial begin #(64'd2000000 * NOPS) $display("FAIL: the bench did not finish"); $finish; end
endmodule

// Is an access longer than on the DE10? Two masters make the same accesses at their own pace, one on upstream's text and one
// on this board's with its longer tRFC and its early refresh; the clk_sys clocks from request to last ack are added up.
module archie_master #(parameter integer SEED = 1, IDLE = 3, NOPS = 100000)
(input clk, input run, input ack, output reg stb, we, output reg [23:2] adr, output reg [31:0] d, output reg [3:0] sel);
integer seed = SEED, ops = 0, beat = 0, idle = 5, t = 0, sum = 0, worst = 0;
initial {stb, we, adr, d, sel} = 0;
always @(posedge clk) if (run && ops < NOPS) begin
	if (stb) begin
		t = t + 1;
		if (ack) begin
			beat = beat + 1;
			if (we || beat == 4) begin
				stb <= 0; beat = 0; ops = ops + 1; sum = sum + t; if (t > worst) worst = t;
				idle = ($unsigned($random(seed)) % 6 == 0) ? $unsigned($random(seed)) % 40 : $unsigned($random(seed)) % IDLE;
			end
		end
	end
	else if (idle > 0) idle = idle - 1;
	else begin
		t = 0; stb <= 1; we <= $unsigned($random(seed)) % 4 == 0; adr <= $random(seed); d <= $random(seed); sel <= $random(seed);
	end
end
endmodule

module archie_speed_tb;
parameter integer SEED = 1, IDLE = 3, NOPS = 100000;
wire clk_mem, clk_sys;
archie_clocks c(.clk_mem(clk_mem), .clk_sys(clk_sys));
reg         rst = 1, go = 0;
wire [15:0] dq0, dq1; wire y0, y1, k0, k1, s0, s1, w0, w1; wire [23:2] a0, a1; wire [31:0] d0, d1; wire [3:0] e0, e1;
archie_master #(SEED, IDLE, NOPS) m0(clk_sys, go, k0, s0, w0, a0, d0, e0);
archie_master #(SEED, IDLE, NOPS) m1(clk_sys, go, k1, s1, w1, a1, d1, e1);
sdram_up up(.sd_clk(clk_mem), .sd_rst(rst), .sd_cke(), .sd_dq(dq0), .sd_addr(), .sd_dqm(), .sd_ba(), .sd_cs_n(), .sd_we_n(),
	.sd_ras_n(), .sd_cas_n(), .sd_ready(y0), .sd_clk_out(), .wb_clk(clk_sys), .wb_dat_i(d0), .wb_dat_o(), .wb_ack(k0),
	.wb_adr(a0), .wb_sel(e0), .wb_cti(3'b010), .wb_stb(s0), .wb_cyc(s0), .wb_we(w0));
sdram dn(.sd_clk(clk_mem), .sd_clk_ph(clk_mem), .sd_rst(rst), .sd_cke(), .sd_dq(dq1), .sd_addr(), .sd_dqm(), .sd_ba(), .sd_cs_n(), .sd_we_n(),
	.sd_ras_n(), .sd_cas_n(), .sd_ready(y1), .sd_clk_out(), .wb_clk(clk_sys), .wb_dat_i(d1), .wb_dat_o(), .wb_ack(k1),
	.wb_adr(a1), .wb_sel(e1), .wb_cti(3'b010), .wb_stb(s1), .wb_cyc(s1), .wb_we(w1));
initial begin
	#12345 rst = 0;
	wait (y0 === 1 && y1 === 1); #1000 go = 1;
	wait (m0.ops == NOPS && m1.ops == NOPS);
	$display("%s speed IDLE %0d: %0d accesses, mean %.3f clocks on the DE10, %.3f here, longest %0d and %0d", m1.sum <= m0.sum ? "PASS" : "FAIL",
		IDLE, NOPS, 1.0 * m0.sum / NOPS, 1.0 * m1.sum / NOPS, m0.worst, m1.worst);
	$finish;
end
initial begin #(64'd1000000 * NOPS) $display("FAIL: the bench did not finish"); $finish; end
endmodule
