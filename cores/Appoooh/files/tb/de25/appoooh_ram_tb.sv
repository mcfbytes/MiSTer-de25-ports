// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/appoooh_memory.sv (renamed to memory_de10) and de25/rtl/appoooh_memory_a5.sv in lockstep: a random download in both
// ROM layouts with addresses past the end, the clearing, then random reads and writes on every port, half of them to one place.
`timescale 1ns/1ps
module appoooh_ram_tb;
reg clk = 0; always #10 clk = ~clk;
reg reset = 1, load_wr = 0, mode = 0, bank = 0, cpu_wr = 0, m1 = 1; reg [18:0] la = 0; reg [7:0] ld = 0, cd = 0; reg [15:0] ca = 0, sa = 0;
reg [11:0] va = 0; reg [14:0] ga = 0; reg [8:0] pa = 0; reg [4:0] cola = 0;
wire [89:0] o0, o1;
`define M(n) (.clk(clk), .reset(reset), .load_wr(load_wr), .robowres_mode(mode), .load_addr(la), .load_data(ld), .cpu_addr(ca), .cpu_bank(bank), \
	.cpu_wr(cpu_wr), .cpu_m1_n(m1), .cpu_dout(cd), .cpu_din(o``n[7:0]), .clearing(o``n[8]), .video_addr(va), .video_data(o``n[16:9]), \
	.gfx_addr(ga), .gfx0(o``n[40:17]), .gfx1(o``n[64:41]), .sample_addr(sa), .sample_data(o``n[72:65]), .pen_addr(pa), .indirect(o``n[80:73]), \
	.color_addr(cola), .color_data(o``n[88:81]))
memory_de10    m0 `M(0);
appoooh_memory m1_ `M(1);
assign o0[89] = 0, o1[89] = 0;
int unsigned bad = 0, seen = 0, hits = 0, x = 32'h2545F491; reg [15:0] last = 0;
function automatic int unsigned rnd(); x ^= x << 13; x ^= x >> 17; x ^= x << 5; return x; endfunction
always @(negedge clk) begin seen++; if (cpu_wr && !reset && ca[15:12] == 4'hF && va == ca[11:0]) hits++; if (o0 !== o1) begin bad++; if (bad < 6) $display("FAIL at %0t: %h, the DE10's %h", $time, o1, o0); end end
task automatic ports(); reg [15:0] a;
	a = rnd() & 1 ? last : 16'(rnd()); if (rnd() & 1) a[15:13] = 3'b111; last = a;
	ca <= a; bank <= 1'(rnd() >> 7); m1 <= 1'(rnd() >> 3); cd <= 8'(rnd()); cpu_wr <= (rnd() & 3) == 0;
	va <= rnd() & 1 ? a[11:0] : 12'(rnd()); ga <= 15'(rnd()); sa <= 16'(rnd()); pa <= 9'(rnd()); cola <= 5'(rnd());
endtask
initial begin int n;
	for (int pass = 0; pass < 4; pass++) begin
		mode <= pass[0]; reset <= 1;
		for (int i = 0; i < (1 << 19) + 2000; i++) begin                    // the whole address space, then single bytes anywhere
			@(posedge clk); load_wr <= (rnd() & 7) != 0; ld <= 8'(rnd()); la <= i < (1 << 19) ? 19'(i) : 19'(rnd()); ports();
		end
		@(posedge clk) load_wr <= 0; reset <= 0;
		repeat (9000) begin @(posedge clk); ports(); end
		if (o1[8]) begin bad++; $display("FAIL still clearing"); end
		for (int i = 0; i < 65536 * 2; i++) begin                           // every ROM byte
			@(posedge clk); ports(); {bank, ca} <= 17'(i); cpu_wr <= 0; m1 <= 1'(rnd()); ga <= 15'(i); sa <= 16'(i); pa <= 9'(i); cola <= 5'(i);
		end
		repeat (400000) begin @(posedge clk); ports(); if ((rnd() & 16'hFFFF) == 0) reset <= 1; else reset <= 0; end
	end
	$display("%s appoooh_ram: %0d clocks, %0d differ, %0d reads of the byte being written", bad == 0 && hits > 10000 ? "PASS" : "FAIL", seen, bad, hits); $finish;
end
endmodule
