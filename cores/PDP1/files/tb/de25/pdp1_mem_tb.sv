// SPDX-License-Identifier: GPL-3.0-or-later
// Each module of pdp1_mem_a5.sv beside the DE10's (m10_*, src/memory.v on pdp1_models.sv) on the same random inputs.
`timescale 1ps/1ps
module pdp1_mem_tb;
reg clk = 0;
always #5000 clk = ~clk;
int t = 0, fails = 0;
int seen [8];

reg  [15:0] a;                                                     // a new one every clock
reg   [7:0] d8;
reg  [12:0] wa;
reg         we;
reg  [31:0] d32;

wire [15:0] ch0, ch1;
m10_pdp1_terminal_charset ch_m(.address(a[11:0]), .clock(clk), .q(ch0));
pdp1_terminal_charset     ch_a(.address(a[11:0]), .clock(clk), .q(ch1));
wire [15:0] bga = a % 40960;
wire [31:0] bg0, bg1;
m10_console_bg_image bg_m(.address(bga), .clock(clk), .q(bg0));
console_bg_image     bg_a(.address(bga), .clock(clk), .q(bg1));
wire [7:0] rb0, rb1, fb0, fb1;
m10_pdp1_vga_rowbuffer rb_m(.clock(clk), .data(d8), .rdaddress(a[12:0]), .wraddress(wa), .wren(we), .q(rb0));
pdp1_vga_rowbuffer     rb_a(.clock(clk), .data(d8), .rdaddress(a[12:0]), .wraddress(wa), .wren(we), .q(rb1));
m10_pdp1_terminal_fb   fb_m(.clock(clk), .data(d8), .rdaddress(a[10:0]), .wraddress(wa[10:0]), .wren(we), .q(fb0));
pdp1_terminal_fb       fb_a(.clock(clk), .data(d8), .rdaddress(a[10:0]), .wraddress(wa[10:0]), .wren(we), .q(fb1));
wire [7:0] ls0, ls1;
m10_line_shift_register ls_m(.clock(clk), .shiftin(d8), .shiftout(ls0), .taps());
line_shift_register     ls_a(.clock(clk), .shiftin(d8), .shiftout(ls1), .taps());
wire [31:0] so0, so1;
wire [255:0] tp0, tp1;
m10_pixel_ring_buffer rg_m(.clock(clk), .shiftin(d32), .shiftout(so0), .taps(tp0));
pixel_ring_buffer     rg_a(.clock(clk), .shiftin(d32), .shiftout(so1), .taps(tp1));

// main memory: port A as the CPU has it, or port B's writes; port A reading what B writes is undefined on both
reg  [11:0] aa, ab;
reg  [17:0] da, db;
reg         wra, wrb, und, und1;
wire [17:0] m0, m1;
m10_pdp1_main_ram mm_m(.address_a(aa), .address_b(ab), .clock_a(clk), .clock_b(clk), .data_a(da), .data_b(db),
	.wren_a(wra), .wren_b(wrb), .q_a(m0), .q_b());
pdp1_main_ram     mm_a(.address_a(aa), .address_b(ab), .clock_a(clk), .clock_b(clk), .data_a(da), .data_b(db),
	.wren_a(wra), .wren_b(wrb), .q_a(m1), .q_b());

// the divider: operands held for 20 clocks, looked at after 17 and until they change; the CPU gives it 47
reg  [33:0] n;
reg  [16:0] dn;
int         age = 0;
wire [33:0] q0, q1;
wire [16:0] r0, r1;
m10_pdp1_cpu_alu_div dv_m(.in_clock(clk), .denom(dn), .numer(n), .quotient(q0), .remain(r0));
pdp1_cpu_alu_div     dv_a(.in_clock(clk), .denom(dn), .numer(n), .quotient(q1), .remain(r1));

task automatic same(input int k, input string name, input bit ok);
	seen[k]++;
	if (!ok) begin
		fails++;
		if (fails < 40) $display("FAIL %s at clock %0d", name, t);
	end
endtask

initial begin
	{a, d8, wa, we, d32, aa, ab, da, db, wra, wrb, und, und1, n} = '0;
	dn = 1;
	repeat (400000) begin
		@(negedge clk);
		if (t > 2) begin
			same(0, "charset", ch0 === ch1);
			same(1, "console", bg0 === bg1);
			same(2, "rowbuffer", rb0 === rb1);
			same(3, "terminal_fb", fb0 === fb1);
			if (!und1) same(4, "main_ram", m0 === m1);
		end
		same(5, "line", ls0 === ls1);
		same(6, "ring", so0 === so1 && tp0 === tp1);
		if (age >= 17) same(7, "div", q0 === q1 && r0 === r1);
		t++;
		a   = t < 100000 ? t[15:0] : 16'($urandom);
		wa  = $urandom_range(3) == 0 ? a[12:0] : 13'($urandom);      // often the word being read
		d8  = 8'($urandom);
		we  = 1'($urandom);
		d32 = $urandom;
		und1 = und;
		aa  = t < 5000 ? t[11:0] : 12'($urandom_range(15));
		ab  = 12'($urandom_range(15));
		da  = 18'($urandom);
		db  = 18'($urandom);
		wra = t >= 5000 && $urandom_range(1) == 0;
		wrb = t >= 5000 && !wra && $urandom_range(3) == 0;
		und = wrb && aa == ab;
		if (age == 20) begin
			age = 0;
			n   = 34'({$urandom, $urandom});
			dn  = $urandom_range(3) == 0 ? 17'($urandom_range(7) + 1) : 17'($urandom);
			if (dn == 0) dn = 17'h1ffff;
			if ($urandom_range(7) == 0) n = '1;
		end
		else age++;
	end
	foreach (seen[k]) if (seen[k] < 10000) begin
		fails++;
		$display("FAIL check %0d ran only %0d times", k, seen[k]);
	end
	$display("pdp1_mem_tb: %0d failures, %0d clocks", fails, t);
	$finish;
end
endmodule
