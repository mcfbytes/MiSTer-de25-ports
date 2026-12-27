// SPDX-License-Identifier: GPL-3.0-or-later
// The keyboard controller in the DE10-Nano's form (clk_2 and its inverse) or, with MISTER_DE25, in the DE25-Nano's
// (clk_32 and two enables), under the same traffic. It writes one line for every clk_2 in which anything it watches
// changed; st_ikbd.sh compares the two files. Both forms see their inputs change in the middle of clk_2's low half.
// Plain: Atari's program does its self-test, commands, keys, mouse and joysticks. +RANDOM=N: N short runs of whatever
// bytes the ROM file holds, each from a random address, reset at a random clk_2, all inputs random; opcodes are counted.
`timescale 1ns/1ps

module tb;
reg clk_32 = 0; always #15.6 clk_32 = ~clk_32;
reg [3:0] ph = 0;
reg en_r = 0, en_f = 0, clk_2 = 0;
always @(posedge clk_32) begin                 // AtariST.sv's ikbd_ph; clk_2 has the edges the enables stand for
	ph   <= ph + 1'd1;
	en_r <= (ph == 0);
	en_f <= (ph == 8);
	if(en_r) clk_2 <= 1;
	if(en_f) clk_2 <= 0;
end

reg res_in = 1, res = 1;
reg [10:0] key = 0; reg [24:0] mouse = 0; reg [7:0] mext = 0;
reg rx = 1; reg [4:0] j1 = 0; reg [5:0] j0 = 0;
wire tx, caps, toggle;
`ifdef MISTER_DE25
always @(posedge clk_32) if(en_r) res <= res_in;
ikbd u (.clk(clk_32), .en_r(en_r), .en_f(en_f), .res(res), .ps2_key(key), .ps2_mouse(mouse), .ps2_mouse_ext(mext),
	.tx(tx), .rx(rx), .caps_lock(caps), .joystick1(j1), .joystick0(j0), .joy_port_toggle(toggle));
`else
always @(posedge clk_2) res <= res_in;
ikbd u (.clk(clk_2), .res(res), .ps2_key(key), .ps2_mouse(mouse), .ps2_mouse_ext(mext),
	.tx(tx), .rx(rx), .caps_lock(caps), .joystick1(j1), .joystick0(j0), .joy_port_toggle(toggle));
`endif

integer f, n = 0, i, j, runs, stop = 0, sent = 0;
initial if($value$plusargs("STOP=%d", stop)) ;   // clk_2 to run at most
reg [255:0] name;
wire [63:0] now = {tx, caps, toggle, u.HD63701V0_M6.ADI, u.HD63701V0_M6.DO, u.HD63701V0_M6.RW, u.HD63701V0_M6.biddi,
	u.mouse_atari, u.matrix_out, u.mouse_active};
reg [63:0] last = 0;
reg txd = 1;
always @(posedge clk_32) if(ph == 14) begin    // both edges of this clk_2 have passed, the next has not come
	n = n + 1;
	if(n == stop) begin $fclose(f); $finish; end
	if(now !== last) begin $fdisplay(f, "%0d %h", n, now); last = now; end
	if(txd && !tx) sent = sent + 1;
	txd = tx;
end

// what the DE10-Nano's text leaves unset at power-up: X here would hide a difference
integer sd = 1;
initial begin
	if($value$plusargs("SEED=%d", sd)) ;
	#1 for(int k = 0; k < 128; k++) u.HD63701V0_M6.biram.bimem[k] = $random(sd);
	u.HD63701V0_M6.core.EXEC.rD = $random(sd);  u.HD63701V0_M6.core.EXEC.rX = $random(sd);
	u.HD63701V0_M6.core.EXEC.rS = $random(sd);  u.HD63701V0_M6.core.EXEC.rSp = $random(sd);
	u.HD63701V0_M6.iopt.PO1R = $random(sd);     u.HD63701V0_M6.iopt.PO2R = $random(sd);
	u.HD63701V0_M6.iopt.PO3R = $random(sd);     u.HD63701V0_M6.iopt.PO4R = $random(sd);
end
// nothing is on the external bus: ikbd.sv leaves DI open, which Quartus ties to 0. Random programs run there too
wire [7:0] ext = $test$plusargs("RANDOM") ? u.HD63701V0_M6.ADI[7:0] ^ u.HD63701V0_M6.ADI[15:8] : 8'h00;
initial force u.HD63701V0_M6.DI = ext;
reg [255:0] seen = 0; integer nop = 0, nx = 0;
always @(posedge clk_32) if(ph == 14 && !res && u.HD63701V0_M6.core.CE && (u.HD63701V0_M6.core.SEQ.PHASE == 16 || u.HD63701V0_M6.core.SEQ.PHASE == 17)) // phEXEC, phEXEC1
	 begin
	seen[u.HD63701V0_M6.core.SEQ.opcode] = 1;
end
always @(posedge clk_32) if(ph == 14 && n > 100 && ^now === 1'bx) nx = nx + 1;

reg mid = 0; always @(posedge clk_32) mid <= (ph == 11);
task clk2(input integer c); begin repeat(c) @(posedge mid); #1; end endtask
task byte_in(input [7:0] b); begin             // 7812.5 bit/s: 256 clk_2 a bit
	rx = 0; clk2(256);
	for(i = 0; i < 8; i = i + 1) begin rx = b[i]; clk2(256); end
	rx = 1; clk2(400);
end endtask
task hit(input [8:0] code); begin
	key = {~key[10], 1'b1, code}; clk2(60000);
	key = {~key[10], 1'b0, code}; clk2(60000);
end endtask

initial begin
	if(!$value$plusargs("OUT=%s", name)) begin $display("FAIL no +OUT="); $finish; end
	f = $fopen(name, "w");
	if($value$plusargs("RANDOM=%d", runs)) begin
		for(j = 0; j < runs; j = j + 1) begin
			res_in = 1; clk2(3 + ($random(sd) & 3));
			for(i = 12'hFEE; i < 4096; i = i + 2)   // every vector, reset last
				{u.HD63701V0_M6.irom.rom[i], u.HD63701V0_M6.irom.rom[i+1]} = {4'hF, 12'($random(sd))};
			res_in = 0;
			for(i = 0; i < 40; i = i + 1) begin
				clk2(20 + ($random(sd) & 63));
				rx = $random(sd); j1 = $random(sd); j0 = $random(sd);
				if(($random(sd) & 3) == 0) key = {~key[10], 1'($random(sd)), 9'($random(sd) & 127)};
				if(($random(sd) & 3) == 0) mouse = {~mouse[24], 24'($random(sd))};
			end
		end
		for(i = 0; i < 256; i = i + 1) nop = nop + seen[i];
		$display("clk_2 %0d, opcodes run %0d of 256, lines with X %0d", n, nop, nx);
		$fclose(f); $finish;
	end
	clk2(40); res_in = 0;
	clk2(500000);                              // the self-test
	byte_in(8'h80); byte_in(8'h01); clk2(400000); // reset; answers F1
	byte_in(8'h1C); clk2(40000);               // interrogate the clock
	hit(9'h01C); hit(9'h05A); hit(9'h175);     // A, Return, cursor up
	for(i = 0; i < 12; i = i + 1) begin mouse = {~mouse[24], 8'd6, 8'd9, 8'h08}; clk2(20000); end
	mouse = {~mouse[24], 8'd0, 8'd0, 8'h09}; clk2(40000);
	byte_in(8'h14); clk2(1000);                // joystick event reports
	j1 = 5'h11; clk2(40000); j1 = 5'h02; j0 = 6'h08; clk2(40000); j1 = 0; j0 = 0; clk2(40000);
	byte_in(8'h16); clk2(40000);               // interrogate the joysticks
	hit(9'h078);                               // F11: the joystick port switch
	res_in = 1; clk2(3); res_in = 0; clk2(300000);
	for(i = 0; i < 256; i = i + 1) nop = nop + seen[i];
	$display("clk_2 %0d, falling edges on tx %0d, opcodes run %0d of 256, lines with X %0d", n, sent, nop, nx);
	if(sent < 20) $display("FAIL the keyboard sent almost nothing");
	$fclose(f);
	$finish;
end
endmodule
