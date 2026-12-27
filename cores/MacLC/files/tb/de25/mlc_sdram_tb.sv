// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/sdram.v as the DE25-Nano builds it, on a strict model of the board's IS42VM16320G-6 (CL2, single words), under
// the core's four users: CPU, floppy windows, download, Ethernet, each with its own handshake, all from clk_sys (every
// second clk_64). Every word is checked at the edge the core reads it on (de25/NOTES.md, "SDRAM"). Run by mlc_sdram.sh.
`timescale 1ps/1ps

module tb;
parameter TCK  = 15384;                        // clk_mem
parameter PH   = 11500;                        // de25/core_mhz: SDRAM_CLK's phase
parameter LOCK = 0;                            // the model's NO_TRAS_LOCKOUT
reg clk = 1; always #(TCK/2) clk = ~clk;
reg clk_sd = 0; always @(clk) clk_sd <= #PH clk;

// the bus round: 32 clk_64, four slots of 8. clk_sys edges are the ones that leave ph even
reg [4:0] ph = 0; always @(posedge clk) ph <= ph + 1'd1;
wire clk_8 = ~ph[2];

reg         init = 1;
wire [15:0] dq; wire [12:0] A; wire [1:0] BA, DM;
wire        ncs, nwe, nras, ncas, sclk;
reg         oe = 0, we = 0, dl_req = 0, eth_req = 0, eth_we = 0, floppy = 0, download = 0;
reg  [23:0] addr = 0, flp_addr = 0, dl_addr = 0, eth_addr = 0;
reg  [15:0] din = 0, dl_din = 0, eth_din = 0;
reg   [1:0] ds = 0;
wire [15:0] dout, cpu_dout, eth_dout;
wire        cpu_done, dl_ack, eth_ack;
// slot 2 is the floppy's, or the download's; the guard covers the two slots before it
wire flp_win = floppy && ph[4:3] == 2'd2, flp_guard = floppy && ph[4:3] != 2'd3, dl_slot = ph[4:3] == 2'd2;

sdram u (.sd_clk(sclk), .sd_data(dq), .sd_addr(A), .sd_dqm(DM), .sd_ba(BA), .sd_cs(ncs), .sd_we(nwe), .sd_ras(nras),
	.sd_cas(ncas), .clk_sd(clk_sd), .init(init), .clk_64(clk), .clk_8(clk_8), .din(din), .dout(dout), .addr(addr), .ds(ds),
	.oe(oe), .we(we), .flp_win(flp_win), .flp_addr(flp_addr), .flp_guard(flp_guard), .dl_req(dl_req), .dl_slot(dl_slot),
	.dl_addr(dl_addr), .dl_din(dl_din), .dl_ack(dl_ack), .eth_req(eth_req), .eth_we(eth_we), .eth_addr(eth_addr),
	.eth_din(eth_din), .eth_ack(eth_ack), .eth_dout(eth_dout), .cpu_done(cpu_done), .cpu_dout(cpu_dout));
st_sdram_model #(.TCK(TCK), .NO_TRAS_LOCKOUT(LOCK)) chip (.clk(sclk), .a(A), .ba(BA), .ncs(ncs), .nras(nras), .ncas(ncas),
	.nwe(nwe), .dqml(DM[0]), .dqmh(DM[1]), .dq(dq));

// 0-255 the CPU's words, 256-383 the Ethernet card's, 384-511 the floppy's (written by the download only), 512-639 the
// download port's while the CPU runs (the floppy loader and the write committer), which the CPU reads back
localparam NW = 640;
reg [23:0] ad [0:NW-1]; reg [15:0] sh [0:NW-1];
integer i, j, wrong = 0, n_cpu = 0, n_wr = 0, n_flp = 0, n_dl = 0, n_eth = 0, viol, run = 0, stuck = 0, nref0;
time    tref = 0, t0;

// clk_sys: `s` samples as a clk_sys register does, values change just after the edge
task sys; begin @(posedge clk); while(ph[0] !== 1'b1) @(posedge clk); end endtask   // ph is still odd: it turns even now

task cpu_read(input integer w); integer k; begin
	sys; #1 addr = ad[w]; oe = 1; ds = $random; k = 0;
	sys; while(!cpu_done && k < 20000) begin sys; k = k + 1; end
	if(k >= 20000) stuck = stuck + 1;
	sys; sys;                                  // the CPU latches two clk_sys after it saw done
	if(cpu_dout !== sh[w]) begin
		wrong = wrong + 1;
		if(wrong < 6) $display("CPU read %h at %0t: %h, not %h", ad[w], $time, cpu_dout, sh[w]);
	end
	n_cpu = n_cpu + 1;
	#1 oe = 0; repeat($random & 1) sys; sys;   // AS high for one clk_sys or two
end endtask
task cpu_write(input integer w, input [15:0] d, input [1:0] m); integer k; begin
	sys; #1 addr = ad[w]; we = 1; din = d; ds = m; k = 0;
	sys; while(!cpu_done && k < 20000) begin sys; k = k + 1; end
	if(k >= 20000) stuck = stuck + 1;
	if(m[0]) sh[w][7:0] = d[7:0];
	if(m[1]) sh[w][15:8] = d[15:8];
	sys; sys; #1 we = 0; din = $random; ds = $random; n_wr = n_wr + 1;
	sys; sys;
end endtask
task dl(input integer w, input [15:0] d); integer k; begin
	sys; #1 dl_addr = ad[w]; dl_din = d; dl_req = 1; k = 0; sh[w] = d;
	sys; while(!dl_ack && k < 20000) begin sys; k = k + 1; end
	if(k >= 20000) stuck = stuck + 1;
	#1 dl_req = 0; dl_din = $random; n_dl = n_dl + 1;
	sys; sys;
end endtask
task eth(input integer w, input wr, input [15:0] d); integer k; begin
	sys; #1 eth_addr = ad[w]; eth_we = wr; eth_din = d; eth_req = 1; k = 0;
	sys; while(!eth_ack && k < 200000) begin sys; k = k + 1; end
	if(k >= 200000) stuck = stuck + 1;
	if(wr) sh[w] = d;
	else if(eth_dout !== sh[w]) begin wrong = wrong + 1; if(wrong < 6) $display("Ethernet read %h: %h, not %h", ad[w], eth_dout, sh[w]); end
	#1 eth_req = 0; eth_din = $random; n_eth = n_eth + 1;
	sys; while(eth_ack) sys;
end endtask

// a window that meets the start-up sequence gets no word on either board
reg fl_ok = 0; always @(posedge clk) if(ph == 5'd0) fl_ok <= 1; else if(u.reset != 0 || init) fl_ok <= 0;

// the floppy: a window in one round of four. floppy.v reads `dout` at the window's last edge, busPhase 3
integer fw = 384;
initial forever begin
	@(posedge clk);
	if(ph == 5'd31) begin #1 floppy = run == 1 && !download && ($random & 3) == 0; fw = 384 + ($random & 127); flp_addr = ad[fw]; end
	else if(ph == 5'd23 && floppy && u.reset == 0 && fl_ok) begin
		n_flp = n_flp + 1;
		if(dout !== sh[fw]) begin wrong = wrong + 1; if(wrong < 6) $display("floppy read %h at %0t: %h, not %h", ad[fw], $time, dout, sh[fw]); end
	end
end

// the longest time between two refreshes, outside the start-up
time t_last = 0;
reg  fresh = 0;
always @(posedge sclk) begin
	if(u.reset != 0) fresh = 0;
	else if({ncs, nras, ncas, nwe} == 4'b0001) begin
		if(fresh && $time - t_last > tref) tref = $time - t_last;
		t_last = $time; fresh = 1;
	end
end

// PRECHARGE ALL comes only in the start-up: a row still open there is an access the start-up cut off
integer dropped = 0; reg op = 0;
always @(negedge sclk) op = chip.open[0] | chip.open[1] | chip.open[2] | chip.open[3];
always @(posedge sclk) if({ncs, nras, ncas, nwe} == 4'b0010 && op) dropped = dropped + 1;

integer cpu_end = 0, eth_end = 0, dl_end = 0;
// the word each of the two is at (-1: none), so that neither expects what the other is changing; dv: written once
integer cpu_w = -1, dl_w = -1; reg [NW-1:0] dv = 0;
initial begin : loader
	integer w;
	wait(run == 1);
	while(!cpu_end) begin
		w = 512 + ($random & 127);
		if(w != cpu_w) begin dl_w = w; dl(w, $random); dv[w] = 1; dl_w = -1; end
		repeat($random & 15) sys; sys;
	end
	dl_end = 1;
end
task pick; begin                                    // j: a word of the CPU's, or one the download port has written
	j = $random & 255;
	if(($random & 3) == 0) begin j = 512 + ($random & 127); if(j == dl_w || !dv[j]) j = $random & 255; end
	cpu_w = j;
end endtask
initial begin : ethernet
	integer w;
	wait(run == 1);
	for(w = 256; w < 384; w = w + 1) eth(w, 1'b1, $random);
	while(!cpu_end) begin eth(256 + ($random & 127), $random & 1, $random); repeat($random & 63) sys; end
	eth_end = 1;
end

initial begin
	for(i = 0; i < NW; i = i + 1) begin
		ad[i] = {1'b0, 23'($random)};
		if(i < 64) ad[i] = 24'h123400 + i;                      // one row
		else if(i < 128) ad[i] = {2'b00, 2'b10, 12'(i * 37), 8'(i)};
		for(j = 0; j < i; j = j + 1) if(ad[i] == ad[j]) ad[i] = ad[i] ^ 24'h15A5A4;
	end
	repeat(40) @(posedge clk); #1 init = 0; t0 = $time;
	wait(u.reset == 0);
	$display("start-up: %0d ns; refreshes between PRECHARGE and LOAD MODE %0d", ($time - t0)/1000, chip.n_ref_pre_mrs);
	download = 1; run = 2;
	for(i = 384; i < 512; i = i + 1) dl(i, $random);            // nothing else runs, as with the ROM
	repeat(16) dl(384 + ($random & 127), $random);
	repeat(40) sys;
	for(i = 0; i < 256; i = i + 1) cpu_write(i, $random, 2'b11);
	download = 0; run = 1;
	for(i = 0; i < 256; i = i + 1) cpu_read(i);
	for(i = 0; i < 60000; i = i + 1) begin
		pick;
		if(($random & 3) != 0) cpu_read(j); else cpu_write(j, $random, $random);
		cpu_w = -1;
		if(($random & 15) == 0) repeat($random & 63) sys;       // the fetch cache answers, or a peripheral
		if(i % 1500 == 750) begin                             // a reset from the menu, at any point of an access
			nref0 = chip.n_mode;
			fork
				begin repeat($random & 31) @(posedge clk); #1 init = 1; repeat(30) @(posedge clk); #1 init = 0; end
				repeat(8) if($random & 1) cpu_write($random & 255, $random, 2'b11); else cpu_read($random & 255);
			join
			if(chip.n_mode != nref0 + 1) begin wrong = wrong + 1; $display("the start-up did not run again"); end
		end
	end
	for(i = 0; i < 256; i = i + 1) cpu_read(i);
	cpu_end = 1; wait(eth_end); wait(dl_end);
	for(i = 512; i < NW; i = i + 1) if(dv[i]) cpu_read(i);
	repeat(40) sys;
	chip.report("chip");
	viol = chip.v_setup + chip.v_hold + chip.v_trp + chip.v_trp_ref + chip.v_trc + chip.v_trfc + chip.v_trrd + chip.v_tras +
	       chip.v_noact + chip.v_actopen + chip.v_refopen + chip.v_dqclash + chip.v_trcd;
	$display("CPU %0d reads %0d writes, floppy %0d, download %0d, Ethernet %0d; wrong %0d, stuck %0d, longest refresh gap %0d ns",
		n_cpu, n_wr, n_flp, n_dl, n_eth, wrong, stuck, tref/1000);
	$display("tRCD %0d, dropped %0d, short-start %0d, late-refresh %0d, all violations %0d", chip.v_trcd,
		dropped, (chip.n_ref_pre_mrs < 8) ? 8 - chip.n_ref_pre_mrs : 0, tref > 10000000 ? 1 : 0, viol);
	if(wrong == 0 && stuck == 0 && viol == 0 && tref > 0 && tref < 10000000 && chip.n_ref_pre_mrs >= 8 && chip.n_mode == 41 && dropped == 0 && n_cpu > 30000 && n_flp > 500 &&
	   n_eth > 500 && n_dl > 5000 && &dv[639:512]) $display("PASS");
	else $display("FAIL");
	$finish;
end
initial begin #(64'd1_000_000_000_000); $display("FAIL: it did not end"); $finish; end
endmodule
