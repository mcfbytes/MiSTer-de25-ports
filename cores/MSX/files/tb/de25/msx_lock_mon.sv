// SPDX-License-Identifier: GPL-3.0-or-later
// For msx_lock.sh, bound into upstream's machine_boot_tb: a hash of the bus, the picture, the sound and the memory port every
// 65536 clocks, and counts that show what the program reached. FAULT turns one bit of the picture over, once.
module msx_lock_mon (
	input logic clk, reset, r800, vde,
	input logic  [8:0] ctl,                 // mreq iorq rd wr m1 rfsh int_rq req, and the OSD's reset
	input logic [15:0] a, input logic [7:0] dout, din,
	input logic [63:0] vid, input logic [31:0] aud, input logic [36:0] mem, input logic [7:0] memq, input logic fdd_rd, uart
);
longint unsigned hb = 1, hv = 1, ha = 1, hm = 1;
int n = 0, lines = 0, m1 = 0, fast = 0, ints = 0, lit = 0, snd = 0, fdd = 0, fault = -1;
int ports [256];
bit m1_q = 0, io_q = 0, rq_q = 0, fd_q = 0;
logic [31:0] aud_q = 0;
initial begin foreach (ports[i]) ports[i] = 0; void'($value$plusargs("fault=%d", fault)); end
function automatic longint unsigned mix(longint unsigned h, longint unsigned d);
	h = (h ^ d) * 64'h9E3779B97F4A7C15; return h ^ (h >> 29);
endfunction
always @(posedge clk) begin
	n <= n + 1;
	hb <= mix(hb, {23'd0, r800, ctl, a, dout, ctl[6] ? din : 8'd0}); hv <= mix(hv, vid ^ 64'(n == fault)); ha <= mix(ha, 64'({uart, aud}));
	hm <= mix(hm, {19'd0, mem, mem[35] ? memq : 8'd0});
	m1_q <= ctl[8] && ctl[4]; io_q <= ctl[7] && !ctl[4]; rq_q <= ctl[2]; fd_q <= fdd_rd; aud_q <= aud;
	if (ctl[8] && ctl[4] && !m1_q) begin m1++; if (r800) fast++; end
	if (ctl[7] && !ctl[4] && !io_q) ports[a[7:0]]++;
	if (ctl[2] && !rq_q) ints++;
	if (vde && vid[31:8] != 0) lit++;
	if (aud != aud_q) snd++;
	if (fdd_rd && !fd_q) fdd++;
	if (m1 == 0 && n == 43000000) begin $display("FAIL the machine did not start in 2 s"); $finish; end
	if (n[15:0] == 16'hFFFF) begin
		lines++; $display("LOCK %0d bus %h picture %h sound %h memory %h", lines, hb, hv, ha, hm);
		if (lines % 10 == 0) begin
			automatic int k = 0; foreach (ports[i]) if (ports[i] != 0) k++;
			$display("COUNT fetches %0d (R800 %0d) interrupts %0d ports used %0d lit %0d sound changes %0d disk loads %0d reset %0d", m1, fast, ints, k, lit, snd, fdd, reset);
		end
	end
end
endmodule
bind machine_boot_tb msx_lock_mon lock_mon (.clk(clk_core), .reset(reset), .r800(sys.MSX.led_r800), .vde(video_bus.DE),
	.ctl({sys.MSX.cpu_bus.mreq, sys.MSX.cpu_bus.iorq, sys.MSX.cpu_bus.rd, sys.MSX.cpu_bus.wr, sys.MSX.cpu_bus.m1, sys.MSX.cpu_bus.rfsh, sys.MSX.cpu_bus.int_rq, sys.MSX.cpu_bus.req, reset}),
	.a(sys.MSX.cpu_bus.addr), .dout(sys.MSX.cpu_bus.data), .din(sys.MSX.d_to_cpu), .vid(64'(video_bus)), .aud({audio_L, audio_R}),
	.mem({sd_ch1.ram_cs, sd_ch1.rnw, sd_ch1.addr, sd_ch1.data}), .memq(sd_ch1.q), .fdd_rd(|sd_rd), .uart(uart_txd));
