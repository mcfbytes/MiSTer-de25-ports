// SPDX-License-Identifier: GPL-3.0-or-later
// laser_t80.sh: LASER310_TOP as the DE25 build makes it, with the real T80 (upstream's harness has a tv80). It boots the
// BASIC ROM to READY, then loads machine-code .VZ programs, each a few clocks later than the last, and each must start.
// Last, a program that writes a byte and reads it back while .VZ files load over it at every clock of its loop.
`timescale 1ns/1ps
module laser_t80_tb;
reg clk = 0;
always #11.64 clk = ~clk;
reg reset_n = 1, dn = 0, wr = 0, dos = 0, turbo = 0, pal = 1;
reg [7:0]  idx = 0, dat = 0;
reg [15:0] adr = 0;
wire vs, hb, vb, ce;
LASER310_TOP dut (
	.CLK10MHZ(1'b0), .CLK42MHZ(clk), .RESET(reset_n), .VGA_RED(), .VGA_GREEN(), .VGA_BLUE(), .VGA_HS(), .VGA_VS(vs),
	.h_blank(hb), .v_blank(vb), .ce_pix(ce), .VIDEO_MODE(1'b0), .video_pal(pal), .AUD_ADCDAT(), .audio_s(),
	.key_strobe(1'b0), .key_pressed(1'b0), .key_code(8'd0), .kbd_pc(1'b0), .SWITCH({7'd0, 1'b1, dos, turbo}),
	.UART_RXD(1'b0), .UART_TXD(), .dn_index(idx), .dn_data(dat), .dn_addr(adr), .dn_wr(wr), .dn_download(dn), .led(), .led2(),
	.arm_1(1'b0), .fire_1(1'b0), .right_1(1'b0), .left_1(1'b0), .down_1(1'b0), .up_1(1'b0),
	.arm_2(1'b0), .fire_2(1'b0), .right_2(1'b0), .left_2(1'b0), .down_2(1'b0), .up_2(1'b0),
	.cass_in(1'b0), .hint_en(1'b1), .tape_overlay_en(1'b1), .tape_turbo_en(1'b1), .tape_audio_en(1'b0), .tape_invert(1'b0),
	.tape_pitch(2'd3), .tape_deck_play(1'b0), .tape_rewind(1'b0), .img_mounted(1'b0), .img_size(64'd0), .sd_lba(), .sd_rd(),
	.sd_ack(1'b0), .sd_buff_addr(9'd0), .sd_buff_dout(8'd0), .sd_buff_wr(1'b0), .tape_ready(), .tape_bad(),
	.disk_img_mounted(2'd0), .img_readonly(1'b0), .disk_sd_lba(), .disk_sd_rd(), .disk_sd_wr(), .disk_sd_ack(2'd0),
	.disk_sd_buff_din(), .disk_activity()
);

integer fails = 0, boots = 0, runs = 0, loads = 0;
function screen(input integer x);        // is READY on the text screen?
	integer i;
	begin
		screen = 0;
		for (i = 0; i < 508; i = i + 1)
			if ({dut.vram_8k.mem[i], dut.vram_8k.mem[i+1], dut.vram_8k.mem[i+2], dut.vram_8k.mem[i+3], dut.vram_8k.mem[i+4]} == "READY")
				screen = 1;
	end
endfunction

task boot(input reg d, input reg t, input reg p);
	integer f; reg old, gone, ok;       // gone: the ROM has cleared the screen of the boot before
	begin
		dos = d; turbo = t; pal = p;
		reset_n = 0; repeat (200) @(negedge clk); reset_n = 1;
		f = 0; old = vs; gone = 0; ok = 0;
		while (!ok && f < 200) begin
			repeat (8192) begin @(negedge clk); if (vs && !old) f = f + 1; old = vs; end
			if (!screen(0)) gone = 1;
			ok = gone && screen(0);
		end
		boots = boots + 1;
		if (ok) $display("ok   READY after %0d frames (DOS %0d, 3x %0d, PAL %0d)", f, d, t, p);
		else begin fails = fails + 1; $display("FAIL no READY in 200 frames (DOS %0d, 3x %0d, PAL %0d)", d, t, p); end
	end
endtask

task send(input [15:0] a, input [7:0] b);
	begin
		@(negedge clk); adr = a; dat = b; wr = 1;
		@(negedge clk); wr = 0;
		repeat (5) @(negedge clk);
	end
endtask

task vz(input [7:0] v, input integer late);  // 7B00: DI; LD A,v; LD (7000h),A; LD (9000h),A; JR $
	integer i; reg [87:0] code;
	begin
		code = {8'hF3, 8'h3E, v, 8'h32, 8'h00, 8'h70, 8'h32, 8'h00, 8'h90, 8'h18, 8'hFE};
		repeat (late) @(negedge clk);
		idx = 1; dn = 1;
		for (i = 0; i < 21; i = i + 1) send(i, 8'h20);
		send(21, 8'hF1); send(22, 8'h00); send(23, 8'h7B);
		for (i = 0; i < 11; i = i + 1) send(24 + i, code[87 - 8*i -: 8]);
		dn = 0;
		repeat (4000) @(negedge clk);
		runs = runs + 1;
		if (dut.vram_8k.mem[0] !== v || dut.BASE_RAM16k.ram.plain.ram.mem[14'h1000] !== v) begin
			fails = fails + 1;
			$display("FAIL .VZ %0d did not run: 7000h %h, 9000h %h, wanted %h", late, dut.vram_8k.mem[0],
				dut.BASE_RAM16k.ram.plain.ram.mem[14'h1000], v);
		end
	end
endtask

// 7B00: DI; LD HL,9100h; loop: LD (HL),A; CP (HL); JR NZ,bad; INC A; JR loop; bad: LD A,A5h; LD (9000h),A; JR $
task freeze(input reg t);
	integer i, k, n, w, bad; reg [143:0] code; reg [7:0] was;
	begin
		code = 144'hF3_21_00_91_77_BE_20_03_3C_18_F9_3E_A5_32_00_90_18_FE;
		idx = 1; dn = 1;
		for (i = 0; i < 21; i = i + 1) send(i, 8'h20);
		send(21, 8'hF1); send(22, 8'h00); send(23, 8'h7B);
		for (i = 0; i < 18; i = i + 1) send(24 + i, code[143 - 8*i -: 8]);
		dn = 0;
		repeat (4000) @(negedge clk);
		bad = 0;
		// one turn of the loop is 37 T states; 1 to 12 body bytes, 7 clocks apart, end the load at every phase of CLK
		for (n = 1; n <= 12 && !bad; n = n + 1)
			for (k = 0; k < (t ? 148 : 444) && !bad; k = k + 1) begin
				w = 0;
				while (!(dut.ACPU_A === 16'h7B04 && dut.CPU_M1_N === 1'b0) && w < 2000) begin @(negedge clk); w = w + 1; end
				repeat (k) @(negedge clk);
				dn = 1;
				for (i = 0; i < 21; i = i + 1) send(i, 8'h20);
				send(21, 8'hF0); send(22, 8'h00); send(23, 8'hA0);
				for (i = 0; i < n; i = i + 1) send(24 + i, 8'h55);
				dn = 0;
				repeat (600) @(negedge clk);
				loads = loads + 1;
				if (w >= 2000 || dut.BASE_RAM16k.ram.plain.ram.mem[14'h1000] === 8'hA5) begin
					bad = 1; fails = fails + 1;
					$display("FAIL the CPU lost a write or read a wrong byte: %0d bytes, clock %0d, 3x %0d", n, k, t);
				end
			end
		was = dut.BASE_RAM16k.ram.plain.ram.mem[14'h1100];
		repeat (600) @(negedge clk);
		if (dut.BASE_RAM16k.ram.plain.ram.mem[14'h1100] === was) begin
			fails = fails + 1; $display("FAIL the write loop does not run (3x %0d)", t);
		end else if (!bad) $display("ok   write loop survives loads at every clock (3x %0d)", t);
	end
endtask

// +part=boot, vz1, vz3, hold1 or hold3 runs one part; none runs them all
integer k;
reg [8*8-1:0] part = "all";
reg all;
initial begin
	if (!$value$plusargs("part=%s", part)) part = "all";
	all = part == "all";
	repeat (10) @(negedge clk);
	boot(1'b0, part == "vz3" || part == "hold3", 1'b1);
	if (all || part == "boot") begin boot(1'b1, 1'b0, 1'b0); boot(1'b1, 1'b1, 1'b1); boot(1'b0, 1'b0, 1'b1); end
	if (all || part == "vz1")   for (k = 0; k < 48; k = k + 1) vz(8'h41 + k, k);
	if (all || part == "hold1") freeze(1'b0);
	if (all) boot(1'b1, 1'b1, 1'b1);
	if (all || part == "vz3")   for (k = 0; k < 12; k = k + 1) vz(8'h81 + k, k);
	if (all || part == "hold3") freeze(1'b1);
	if (fails || !(boots + runs + loads)) $display("FAIL %0d", fails);
	else $display("DONE %0s: %0d boots, %0d programs, %0d loads over a running program", part, boots, runs, loads);
	$finish;
end
endmodule
