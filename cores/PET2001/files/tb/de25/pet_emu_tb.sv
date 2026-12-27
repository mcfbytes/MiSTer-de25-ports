// SPDX-License-Identifier: GPL-3.0-or-later
// The whole core without the shell (tb/de25/pet_bench.sh emu): emu, five 6502s, the real ROMs, an image in drive 8.
// BASIC must come up, list the directory and save it as a file, and the file must be on the disk. On the way, for drive 8:
//   pairs   every ph2_r of the controller is followed by its ph2_f, and the reverse
//   head    no sync passes the head later than 64 clocks after a transfer started, and before it ended
`timescale 1ns/1ps
module pet_emu_tb;
bit clk = 0; always #9 clk = ~clk;
logic rst = 1;
emu dut (.CLK_50M(clk), .PLL_REFCLK(clk), .PLL_REFRST(1'b0), .RESET(rst), .DDRAM_BUSY(1'b0), .DDRAM_DOUT(64'd0),
	.DDRAM_DOUT_READY(1'b0), .HDMI_WIDTH(12'd1920), .HDMI_HEIGHT(12'd1080));

`define DRV dut.ieee_drive.drive[0].drv
`define RAM dut.hw.pet2001ram.plain.ram.mem
`define VRAM dut.hw.pet2001vram.plain.ram.mem
int pairs = 0, heads = 0, held = 0, busy_n = 0; bit half = 0, seen = 0, sync_l = 1;
always @(posedge clk) begin
	if (`DRV.drv_logic.ph2_r_ctl) begin if (half) pairs++; half = 1; seen = 1; end
	else if (`DRV.drv_logic.ph2_f_ctl) begin if (!half && seen) pairs++; half = 0; end
	if (`DRV.halt_ctl) held++;
	busy_n = `DRV.sd_busy[`DRV.drv_act] ? busy_n + 1 : 0;
	if (sync_l && !`DRV.drv_sync_i && busy_n > 64) heads++;
	sync_l = `DRV.drv_sync_i;
end

function automatic int readys();                // how often "READY." stands on the screen
	readys = 0;
	for (int i = 0; i < 994; i++) if (`VRAM[i] == 8'h12 && `VRAM[i+1] == 8'h05 && `VRAM[i+2] == 8'h01 && `VRAM[i+3] == 8'h04
		&& `VRAM[i+4] == 8'h19 && `VRAM[i+5] == 8'h2E) readys++;
endfunction
function automatic bit listed();                // "BLOCKS FREE" in the program the directory became
	automatic byte unsigned w [11] = '{"B","L","O","C","K","S"," ","F","R","E","E"};
	listed = 0;
	for (int i = 'h401; i < 'h1000; i++) begin
		automatic bit ok = 1;
		for (int k = 0; k < 11; k++) if (`RAM[i+k] != w[k]) ok = 0;
		if (ok) listed = 1;
	end
endfunction
function automatic bit saved();                 // a closed PRG named A in some directory sector
	saved = 0;
	for (int i = 0; i + 20 < dut.hps_io.size; i++)
		if (dut.hps_io.disk[i] == 8'h82 && dut.hps_io.disk[i+3] == 8'h41 && dut.hps_io.disk[i+4] == 8'hA0 && dut.hps_io.disk[i+18] == 8'hA0) saved = 1;
endfunction
function automatic bit stored();                // one sector holds its load address 0401h and the first 50 bytes of the program
	stored = 0;
	for (int i = 0; i + 255 < dut.hps_io.size; i += 256) if (dut.hps_io.disk[i+2] == 8'h01 && dut.hps_io.disk[i+3] == 8'h04) begin
		automatic bit ok = 1;
		for (int k = 0; k < 50; k++) if (dut.hps_io.disk[i+4+k] != `RAM['h401+k]) ok = 0;
		if (ok) stored = 1;
	end
endfunction
task screen();
	for (int y = 0; y < 25; y++) begin
		automatic string l = "";
		for (int x = 0; x < 40; x++) begin
			automatic logic [6:0] c = `VRAM[y*40+x][6:0];
			l = {l, string'(c < 32 ? 8'(c) + 8'd64 : c < 64 ? 8'(c) : 8'd35)};
		end
		$display("  |%s|", l);
	end
endtask
task keys(input byte unsigned k [10], input int n);   // straight into BASIC 4's keyboard buffer
	for (int i = 0; i < n; i++) `RAM[16'h26F + i] <= k[i];
	@(posedge clk); `RAM[16'h9E] <= 8'(n); @(posedge clk);
endtask
task until_ready(input int n, input int ms, input string what);
	for (int t = 0; t < ms; t++) begin repeat (56000) @(posedge clk); if (readys() >= n) return; end
	screen(); $display("FAIL pet_emu: %s, no READY. in %0d ms (%0d reads, %0d writes, held %0d clocks)", what, ms, dut.hps_io.reads, dut.hps_io.writes, held);
	$finish; wait (0);
endtask
bit ok_dir, ok_save, ok_data;
int max_ms = 0;                                 // +MAXMS: stop after so many ms, to measure the speed
initial if ($value$plusargs("MAXMS=%d", max_ms)) begin
	repeat (max_ms) repeat (56000) @(posedge clk);
	screen(); $display("STOPPED pet_emu after %0d ms, %0d reads, %0d writes, held %0d", max_ms, dut.hps_io.reads, dut.hps_io.writes, held); $finish;
end
function void step(input string what);
	$display("  step: %s at %0d ms, %0d reads, %0d writes, held %0d clocks", what, longint'($time) / 1008000, dut.hps_io.reads, dut.hps_io.writes, held); $fflush;
endfunction
initial begin
	repeat (50) @(posedge clk); rst <= 0;
	until_ready(1, 4000, "start");
	step("BASIC");
	repeat (56000 * 1500) @(posedge clk);           // the drive's self-test
	step("self-test");
	if (dut.hps_io.reads == 0) begin $display("FAIL pet_emu: the drive asked for no track"); $finish; wait (0); end
	keys('{"L", 8'hCF, "\"", "$", "0", "\"", ",", "8", 8'd13, 8'd0}, 9);
	until_ready(2, 30000, "directory");
	ok_dir = listed(); step("directory");
	keys('{"S", 8'hC1, "\"", "0", ":", "A", "\"", ",", "8", 8'd13}, 10);
	until_ready(3, 60000, "save"); step("save");
	repeat (56000 * 1500) @(posedge clk);           // the drive writes a changed track back after half a second
	ok_save = saved(); ok_data = stored();
	screen();
	$display("%s pet_emu: directory %0d, file on the disk %0d, its data %0d, %0d reads, %0d writes, unpaired phases %0d, syncs during a load %0d, held %0d clocks",
		ok_dir && ok_save && ok_data && pairs == 0 && heads == 0 && dut.hps_io.writes > 0 ? "PASS" : "FAIL",
		ok_dir, ok_save, ok_data, dut.hps_io.reads, dut.hps_io.writes, pairs, heads, held);
	$finish;
end
endmodule
