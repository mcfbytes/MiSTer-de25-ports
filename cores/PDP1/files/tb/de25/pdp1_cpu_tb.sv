// SPDX-License-Identifier: GPL-3.0-or-later
// cpu.v with its main RAM: programs of random instructions, 128 random words a round, one line for each instruction run, with its clock.
`timescale 1ps/1ps
module pdp1_cpu_tb;
reg clk = 0;
always #10000 clk = ~clk;

reg         rst = 1, hw = 0, wr = 0, avail = 1;
reg  [11:0] wa;
reg  [17:0] wd, tw = 18'o123456, tape = 18'o654321, pads = 18'o600003;
reg   [5:0] sw = 6'b010110;
wire [11:0] ma, pc;
wire [17:0] di, mb, ac, io;
wire        we;
pdp1_main_ram ram(.address_a(ma), .address_b(wa), .clock_a(clk), .clock_b(clk), .data_a(mb), .data_b(wd), .wren_a(we),
	.wren_b(wr), .q_a(di), .q_b());
cpu cpu(.clk(clk), .rst(rst), .MEM_ADDR(ma), .DI(di), .MEM_BUFF(mb), .WRITE_ENABLE(we), .AC(ac), .IO(io), .PC(pc), .BUS_out(),
	.gamepad_in(pads), .pixel_x_out(), .pixel_y_out(), .pixel_brightness(), .pixel_shift_out(), .halt(), .typewriter_char_out(),
	.typewriter_strobe_out(), .typewriter_char_in(6'o25), .typewriter_strobe_in(1'b0), .typewriter_strobe_ack(),
	.send_next_tape_char(), .is_char_available(avail), .tape_rcv_word(tape), .start_address(12'd0), .cpu_running(1'b1),
	.hw_mul_enabled(hw), .crt_wait(1'b0), .console_switches(11'd0), .test_word(tw), .test_address(18'd0), .sense_switches(sw));

int ran [32], shifts [16], count [10], xct = 0, indirect = 0;
localparam bit [4:0] SHOP [12] = '{1, 2, 3, 5, 6, 7, 9, 10, 11, 13, 14, 15};

function automatic [17:0] word();                                  // a random instruction; data words come from it as well
	bit [4:0] op;
	bit [8:0] c;
	int       k;
	k = $urandom_range(9);
	if (k < 4) begin                                               // a shift, its count spread over 0 to 9
		c = 0;
		for (int b = 0; b < 9; b++) c[b] = $urandom_range(8) < k * 3 + 1;
		return {5'o33, 4'(SHOP[$urandom_range(11)]), c};
	end
	if (k < 7) begin                                               // arithmetic on the round's words
		op = 5'o20 + 5'($urandom_range(7));
		return {op, 1'($urandom), 12'($urandom_range(127))};
	end
	if (k == 7) return 18'($urandom) & 18'o777777;                  // anything, repaired below
	op = $urandom_range(1) ? 5'o10 : 5'o11;                         // load AC or IO
	return {op, 1'($urandom), 12'($urandom_range(127))};
endfunction

function automatic [17:0] fix(input [17:0] w);                     // few xct chains, no szs 6, operands inside the round
	if (w[17:13] == 5'o4 && w[3:0] != 0) w[17:13] = 5'o37;
	if (w[17:13] == 5'o32 && w[5:3] == 3'd6) w[5:3] = 3'd5;
	if (w[17:13] < 5'o32) begin
		w[11:7] = 0;
		w[12]   = w[12] && w[1:0] == 0;                             // some go through an indirect address
	end
	return w;
endfunction

initial begin
	automatic int gaps = 0;
	automatic bit [7:0] prev = 0;
	void'($urandom(32'h1961));
	for (int r = 0; r < 400; r++) begin
		rst = 1;
		hw  = r[0];
		sw  = 6'($urandom);
		for (int k = 0; k < 128; k++) begin
			@(negedge clk);
			wr = 1;
			wa = 12'(k);
			wd = k > 100 && k[0] ? 18'($urandom) : fix(word());
		end
		@(negedge clk) wr = 0;
		repeat (4) @(negedge clk);
		rst = 0;
		// a round ends after 100 instructions or 200,000 clocks (an indirect address that points at itself never ends)
		for (int n = 0, c = 0; n < 100 && c < 200000; c++) begin
			@(negedge clk);
			if (cpu.cpu_state == 8'd65 && cpu.PREV_IR[17:13] == 5'o4 && prev == 8'd125) xct++;
			if (cpu.cpu_state == 8'd63 && prev == 8'd75) indirect++;
			prev = cpu.cpu_state;
			if (cpu.cpu_state == 8'd126) begin                         // the clock after execute
				n++;
				ran[cpu.PREV_IR[17:13]]++;
				if (cpu.PREV_IR[17:13] == 5'o33) begin
					shifts[cpu.PREV_IR[12:9]]++;
					count[$countones(cpu.PREV_IR[8:0])]++;
				end
				$display("%0d %o: at %0d %o ac %o io %o pc %o ov %b pf %b mb %o", r, cpu.PREV_IR, c, di, ac, io, pc, cpu.OV, cpu.PF, mb);
			end
		end
	end
	for (int k = 5'o20; k < 5'o30; k++) gaps += ran[k] < 100;         // add, sub, idx, isp, sad, sas, mul/mus, div/dis
	gaps += ran[5'o33] < 100;
	foreach (SHOP[k]) gaps += shifts[SHOP[k]] < 100;
	foreach (count[k]) gaps += count[k] < 20;
	for (int k = 0; k < 32; k++) if (!(k inside {0, 4, 6, 5'o17, 5'o36})) gaps += ran[k] < 20;
	gaps += xct < 100;
	gaps += indirect < 1000;
	$display("ran %p, xct %0d, indirect %0d", ran, xct, indirect);
	$display("END %0d gaps", gaps);
	$finish;
end
endmodule
