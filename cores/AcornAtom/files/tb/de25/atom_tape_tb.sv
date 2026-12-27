// SPDX-License-Identifier: GPL-3.0-or-later
// The tape deck as the DE25-Nano builds it beside upstream's text (atom_tape_up): one file downloaded, played to its end in
// starts and stops, rewound; every output after every clock. +in=FILE +seed=N
`timescale 1ns/1ps
module atom_tape_tb;
reg clk = 0;
always #5 clk = ~clk;
reg         dl = 0, wr = 0, tick = 0, ce = 0, rewind = 0;
reg  [24:0] addr = 0;
reg   [7:0] data = 0;
reg  [15:0] pc = 0;
wire        w_u, w_a;
localparam N = 2 + 1 + 64 + 1 + 104 + 4 + 16*3 + 17 + 2 + 5 + 9 + 1;
wire [N-1:0] u, a;
wire [4:0]  idx;
wire        loaded, playing;
`define PINS(W, O) (.clk(clk), .reset(1'b0), .dl_in(dl), .wr_in(wr), .addr_in(addr), .data_in(data), .dl_wait(W), .tick(tick), .cpu_addr(pc), .cpu_ce(ce), \
	.rewind(rewind), .fast_sel(1'b1), .level(O[0]), .loaded(O[1]), .playing(O[2]), .turbo(O[3]), .played(O[4+:32]), .total(O[36+:32]), .hdr_ok(O[68]), .hdr_name(O[69+:104]), \
	.hdr_len(O[173+:4]), .hdr_exec(O[177+:16]), .hdr_load(O[193+:16]), .file_lo(O[209+:16]), .file_hi(O[225+:17]), .between(O[242]), .prev_basic(O[243]), \
	.file_idx(O[244+:5]), .info_req(O[249]), .info(O[250+:8]))
atom_tape_up #(.CLK_HZ(32000)) up `PINS(w_u, u);
atom_tape    #(.CLK_HZ(32000)) a5 `PINS(w_a, a);
assign idx = u[244+:5];
assign loaded = u[1];
assign playing = u[2];
integer fi, ch, n = 0, bad = 0, seed, files = 0, names = 0, infos = 0, i;
reg  [31:0] most = 0;
reg [103:0] nm = 0;
string  fn;
always @(negedge clk) begin
	n = n + 1;
	// the header fields mean something only while there is a next file
	if (u[68:0] !== a[68:0] || w_u !== w_a || u[257:242] !== a[257:242] || (u[68] && u[241:69] !== a[241:69])) begin
		if (bad < 4) $display("BAD at clock %0d: up %h a5 %h", n, u, a);
		bad = bad + 1;
	end
	if (idx > files) files = idx;
	if (u[68] && u[69+:104] != nm) begin names = names + 1; nm = u[69+:104]; end
	if (u[4+:32] > most) most = u[4+:32];
	if (u[249]) infos = infos + 1;
end
always @(posedge clk) begin
	#1 tick = ($urandom % 24) == 0;
	// the kernel's read routine, left now and then for longer than the deck runs on
	ce = $urandom % 3 == 0;
	pc = (n % 400000) > 380000 ? 16'hFE66 : 16'hFB8A + 16'($urandom % 40);
end
initial begin
	if (!$value$plusargs("in=%s", fn) || !$value$plusargs("seed=%d", seed)) $fatal(1, "+in= +seed=");
	void'($urandom(seed));
	repeat (5) @(posedge clk);
	fi = $fopen(fn, "rb"); ch = $fgetc(fi);
	#2 dl = 1;
	repeat (3) @(posedge clk);
	while (ch >= 0) begin
		@(posedge clk); #2 wr = 0;
		if (!w_u && $urandom % 4 == 0) begin
			wr = 1; data = ch[7:0]; ch = $fgetc(fi);
			@(posedge clk); #2 wr = 0; addr = addr + 1;
			repeat (3) @(posedge clk);
		end
	end
	#2 dl = 0;
	while (infos == 0) @(posedge clk);
	repeat (100) @(posedge clk);
	if (!loaded) begin $display("FAILED: atom_tape, not loaded"); $fatal(1); end
	for (i = 0; i < 10000000 && u[4+:32] < u[36+:32]; i = i + 1) @(posedge clk);
	#2 rewind = 1; repeat (10) @(posedge clk); #2 rewind = 0;
	repeat (300000) @(posedge clk);
	if (bad != 0) $display("FAILED: atom_tape, %0d clocks differ", bad);
	else if (names < 1) $display("FAILED: atom_tape, %0d file names seen, the bench proves nothing", names);
	else if (most < u[36+:32] / 2 && most < 300000) $display("FAILED: atom_tape, the tape did not play");
	else $display("PASSED: atom_tape, %0d clocks, %0d files entered, %0d names, played %0d of %0d ticks", n, files, names, most, u[36+:32]);
	$finish;
end
endmodule
