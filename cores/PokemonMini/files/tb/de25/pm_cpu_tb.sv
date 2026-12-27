// SPDX-License-Identifier: GPL-3.0-or-later
// rtl/minx.sv as the DE25 build reads it in lockstep with upstream's text (up_*, made by pm_cpu.sh): the same BIOS, RAM,
// cartridge, keys and 32 kHz enable, every output and CPU register compared on both edges of the clock. The timers, whose
// behaviour the port changes on purpose, are the DE25's on both sides (tb/de25/pm_rt_tb.sv counts those).
`timescale 1ns/1ps
module tb;
reg clk = 0;
always #15.625 clk = ~clk;
integer MS = 200, SEED = 1, S, i, j, ops = 0, errors = 0, frames = 0, writes = 0, fetches = 0, lcd = 0;

reg [7:0] bios [0:4095], cart [0:2097151];
reg [7:0] n_ram [0:4095], u_ram [0:4095];

reg [2:0] pre = 0;
always @(posedge clk) pre <= pre + 1'd1;
wire      ce4 = &pre;
reg [6:0] div = 0;                                    // a tick each 122 of the 4 MHz enables: any rate will do here
always @(posedge clk) if (ce4) div <= (div == 7'd121) ? 7'd0 : div + 1'd1;
wire      tick = ce4 & (div == 7'd121);

reg       reset = 1, validate = 0;
reg [8:0] keys = 0;
reg [7:0] rx = 0;
reg [3:0] ry = 0;
reg       ee_we = 0;
reg [12:0] ee_a = 0;
reg [7:0] ee_d = 0;

// the RAM's read in the clock of a write (RDW): inverted data on the DE25 side, where pm_spram.sv leaves it undefined, and the
// new data on upstream's, as its altsyncram gives it
`define PORTS(X, RDW) \
	wire [7:0] X``_out; wire [23:0] X``_a; wire [1:0] X``_st; wire X``_wr, X``_rd, X``_fc, X``_br, X``_ba, X``_sp, X``_ru, X``_ew; \
	wire [5:0] X``_co; wire [7:0] X``_lc, X``_eq; wire [1:0] X``_vo; reg [7:0] X``_in; reg [7:0] X``_bq, X``_rq, X``_c1, X``_cq; \
	always @(posedge clk) begin \
		X``_bq <= bios[X``_a[11:0]]; X``_rq <= X``_ram[X``_a[11:0]]; X``_c1 <= cart[X``_a[20:0]]; X``_cq <= X``_c1; \
		if (X``_wr && X``_st == 2'd2 && X``_a >= 24'h1000 && X``_a < 24'h2000) begin X``_ram[X``_a[11:0]] <= X``_out; X``_rq <= RDW; end \
	end \
	always @(*) X``_in = (X``_a < 24'h1000) ? X``_bq : (X``_a < 24'h2000) ? X``_rq : X``_cq;
`define CONN(X) (.clk(clk), .clk_ce_4mhz(ce4), .clk_rt(1'b0), .clk_rt_ce(tick), .reset(reset), .data_in(X``_in), .keys_active(keys), .F(4'd0), \
	.pk(), .pl(), .i01(), .data_out(X``_out), .address_out(X``_a), .bus_status(X``_st), .read(X``_rd), .read_interrupt_vector(), .write(X``_wr), \
	.sync(), .iack(), .lcd_contrast(X``_co), .lcd_read_x(rx), .lcd_read_y(ry), .lcd_read_column(X``_lc), .frame_complete(X``_fc), \
	.bus_request(X``_br), .bus_ack(X``_ba), .sound_pulse(X``_sp), .sound_volume(X``_vo), .rumble(X``_ru), .validate_rtc(validate), \
	.eeprom_internal_we(X``_ew), .eeprom_we(ee_we), .eeprom_address(ee_a), .eeprom_write_data(ee_d), .eeprom_read_data(X``_eq));
`PORTS(n, ~n_out)
`PORTS(u, u_out)
minx    n_minx `CONN(n)
up_minx u_minx `CONN(u)

wire [66:0] n_all = {n_out, n_a, n_st, n_wr, n_rd, n_fc, n_br, n_ba, n_sp, n_ru, n_ew, n_co, n_lc, n_eq, n_vo, 1'b0};
wire [66:0] u_all = {u_out, u_a, u_st, u_wr, u_rd, u_fc, u_br, u_ba, u_sp, u_ru, u_ew, u_co, u_lc, u_eq, u_vo, 1'b0};
`define REGS(X) {X.cpu.BA, X.cpu.HL, X.cpu.IX, X.cpu.IY, X.cpu.SP, X.cpu.PC, X.cpu.alu_A, X.cpu.alu_B, X.cpu.alu_R, \
	X.cpu.SC, X.cpu.CB, X.cpu.NB, X.cpu.BR, X.cpu.EP, X.cpu.XP, X.cpu.YP}
wire [199:0] n_reg = `REGS(n_minx);                      // the CPU's registers, so that a fault shows before it is stored
wire [199:0] u_reg = `REGS(u_minx);
reg  [23:0] a_q = 0;
reg         fc_q = 0;
reg [10:0]  table_ [0:767];
reg [767:0] seen = 0;                                  // the entries of the opcode table (604 are in use) that were executed
always @(clk) begin
	#2;                                                 // after the edge's registers have moved
	if (n_all !== u_all || n_reg !== u_reg) begin
		errors = errors + 1;
		if (errors < 5) $display("  %0t: %h %h, upstream %h %h", $time, n_all, n_reg, u_all, u_reg);
	end
	if (n_a != a_q) fetches = fetches + 1;
	if (n_fc && !fc_q) frames = frames + 1;
	a_q = n_a; fc_q = n_fc;
end
always @(posedge clk) begin
	if (n_wr) writes = writes + 1;
	if (n_minx.cpu.state == 3'd2 && table_[n_minx.cpu.extended_opcode] != 0) seen[n_minx.cpu.extended_opcode] = 1;
	if (n_wr && n_a == 24'h20FF) lcd = lcd + 1;
	if (ce4) begin rx <= (rx == 8'd95) ? 8'd0 : rx + 1'd1; if (rx == 8'd95) ry <= (ry == 4'd7) ? 4'd0 : ry + 1'd1; end
end

initial begin
	void'($value$plusargs("MS=%d", MS));
	void'($value$plusargs("SEED=%d", SEED));
	$readmemh("bios.mem", bios);
	S = SEED;
	// SEED 0: the free BIOS, no cartridge. Else random code: every vector points into a cartridge of random bytes, without
	// HALT and SLP (CE AE, CE AF) or an opcode the table does not have; a reset each 0.25 ms starts at another place
	$readmemh("rom/translation_rom.mem", table_);
	for (i = 0; i < 2097152; i = i + 1) begin
		cart[i] = (SEED == 0) ? 8'hFF : 8'($random(S));
		if (SEED != 0 && ($random(S) & 3) == 0) cart[i] = ($random(S) & 1) ? 8'hCE : 8'hCF;   // the two prefixes, often
		if (SEED != 0 && (cart[i] == 8'h7C || cart[i] == 8'hFE)) cart[i] = 8'hFF;
		if (SEED != 0 && i > 0 && ((cart[i - 1] == 8'hCE && (cart[i][7:1] == 7'h57 || table_[{2'd1, cart[i]}] == 0)) ||
			(cart[i - 1] == 8'hCF && table_[{2'd2, cart[i]}] == 0))) cart[i] = 8'h00;
	end
	if (SEED != 0) for (i = 0; i < 4096; i = i + 1) bios[i] = (i % 2) ? 8'h21 + 8'($random(S) & 31) : 8'($random(S));
	for (i = 0; i < 4096; i = i + 1) begin n_ram[i] = 0; u_ram[i] = 0; end
	repeat (200) @(posedge clk);
	#1 reset = 0;
	for (i = 0; i < MS; i = i + 1) begin
		if (SEED == 0) #1000000;
		else repeat (4) begin
			#230000;
			reset = 1;
			for (j = 0; j < 128; j = j + 1) bios[j] = (j % 2) ? 8'h21 + 8'($random(S) & 31) : 8'($random(S));
			#20000; reset = 0;
		end
		if (i % 7 == 3)  keys = 9'($random(S));
		if (i % 7 == 5)  keys = 0;
		if (i == 5)      validate = 1;
		if (i == 6)      validate = 0;
		if (i % 50 == 40) begin @(posedge clk); #1 ee_we = 1; ee_a = 13'($random(S)); ee_d = 8'($random(S)); @(posedge clk); #1 ee_we = 0; end
		if (i == MS / 2) begin reset = 1; #20000; reset = 0; end
	end
	for (i = 0; i < 768; i = i + 1) if (seen[i]) ops = ops + 1;
	if (fetches < 1000 || writes < 100 || (SEED == 0 && (frames == 0 || lcd == 0)) || (SEED != 0 && ops < 560)) begin errors = errors + 1; $display("  the machine did not run"); end
	$display("%s: pm_cpu seed %0d, %0d ms, %0d addresses, %0d writes (%0d to the LCD), %0d frames, %0d of 604 opcodes, %0d errors",
		errors ? "FAILED" : "PASSED", SEED, MS, fetches, writes, lcd, frames, ops, errors);
	$finish;
end
endmodule
