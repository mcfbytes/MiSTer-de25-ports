// SPDX-License-Identifier: GPL-3.0-or-later
// The three RAM forms of this port beside upstream's text (tb/de25/svi_units.sh makes the _up modules from the sources),
// random traffic, every output compared at every clock. The M20K stub gives X during a write, as DONT_CARE allows.
`timescale 1ns/1ps
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "")
	(input wire clock0, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output reg [width_a-1:0] q_a);
reg [width_a-1:0] mem [0:numwords_a-1];
integer i;
initial for (i = 0; i < numwords_a; i = i + 1) mem[i] = 0;
always @(posedge clock0) if (wren_a) begin mem[address_a] <= data_a; q_a <= {width_a{1'bx}}; end else q_a <= mem[address_a];
endmodule

module svi_units_tb;
reg clk = 0; always #5 clk = ~clk;
integer bad_d = 0, bad_s = 0, bad_v = 0, seed = 7, n, collide = 0, wr_seen = 0;

// ---- the sector buffer. One port at a time may touch a byte: wd1793 waits while the host moves a sector
reg [10:0] aa = 0, ab = 0; reg [7:0] da = 0, db = 0; reg wa = 0, wb = 0;
wire [7:0] ua, ub, na, nb;
wd1793_dpram_up u_d(.clock(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(ua), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(ub));
wd1793_dpram    n_d(.clock(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(na), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(nb));

// ---- spram as Svi328.sv uses it, against new data on a write
reg [13:0] sa = 0; reg [7:0] sd = 0; reg sw = 0;
wire [7:0] sq; reg [7:0] rq = 0; reg [7:0] rm [0:16383];
spram #(14) n_s(.clock(clk), .address(sa), .data(sd), .wren(sw), .q(sq));
always @(posedge clk) if (sw) begin rm[sa] <= sd; rq <= sd; end else rq <= rm[sa];

// ---- the SV-806 display RAM: the CPU may write the cell the CRTC reads, and both must see the old byte
reg mpx = 0, wrn = 1, vr = 0; reg [15:0] ca = 0; reg [13:0] ma = 0; reg [7:0] cd = 0;
wire [7:0] u1, u2, n1, n2;
sv806_ram_up u_v(.clk(clk), .mpx(mpx), .cpu_wr_n(wrn), .vram(vr), .cpu_addr(ca), .crtc_ma(ma), .cpu_din(cd), .o_crt(u1), .o_cpu(u2));
sv806_ram_a5 n_v(.clk(clk), .mpx(mpx), .cpu_wr_n(wrn), .vram(vr), .cpu_addr(ca), .crtc_ma(ma), .cpu_din(cd), .o_crt(n1), .o_cpu(n2));

integer i;
initial begin
	for (i = 0; i < 16384; i = i + 1) rm[i] = 0;
	for (i = 0; i < 2048; i = i + 1) begin                 // every byte written once before it is compared
		@(posedge clk); #1 aa = i; ab = i ^ 1024; da = i * 3; wa = 1; wb = 0; ca = i; cd = i * 5; mpx = 1; wrn = 0; vr = 1; ma = ~i;
	end
	@(posedge clk); #1 wa = 0; wrn = 1;
	repeat (3) @(posedge clk);
	for (n = 0; n < 200000; n = n + 1) begin
		@(posedge clk);
		if (ua !== na || ub !== nb) bad_d = bad_d + 1;
		if (rq !== sq) bad_s = bad_s + 1;
		if (u1 !== n1 || u2 !== n2) bad_v = bad_v + 1;
		#1;
		aa = $random(seed) & 63; ab = $random(seed) & 63; da = $random(seed); db = $random(seed);
		wa = $random(seed); wb = $random(seed);
		if (aa == ab && (wa || wb)) ab = ab ^ 64;
		sa = $random(seed) & 31; sd = $random(seed); sw = $random(seed);
		ca = $random(seed) & 15; ma = $random(seed) & 15; cd = $random(seed); mpx = $random(seed); wrn = $random(seed); vr = $random(seed);
		if (sw) wr_seen = wr_seen + 1;
		if (mpx && !wrn && vr && ca[10:0] == ma[10:0]) collide = collide + 1;
	end
	if (bad_d == 0 && bad_s == 0 && bad_v == 0 && collide > 500 && wr_seen > 50000)
		$display("PASS svi_units RAMs: %0d clocks, %0d writes under a CRTC read", n, collide);
	else $display("FAIL svi_units RAMs: sector buffer %0d, spram %0d, display RAM %0d differences; %0d meetings", bad_d, bad_s, bad_v, collide);
	$finish;
end
endmodule
