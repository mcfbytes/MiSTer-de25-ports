// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/coco_units.sh: the RAM forms, the $FF40 registers and the block address of the CoCo2 port.
`timescale 1ns/1ps
module altera_syncram #(parameter operation_mode = "", width_a = 1, widthad_a = 1, numwords_a = 2, outdata_reg_a = "",
	outdata_aclr_a = "", clock_enable_input_a = "", clock_enable_output_a = "", read_during_write_mode_port_a = "",
	power_up_uninitialized = "", init_file = "", ram_block_type = "", intended_device_family = "", lpm_type = "",
	width_b = 1, widthad_b = 1, numwords_b = 2, address_reg_b = "", outdata_reg_b = "", outdata_aclr_b = "",
	clock_enable_input_b = "", clock_enable_output_b = "", read_during_write_mode_mixed_ports = "")
	(input wire clock0, clock1, input wire [widthad_a-1:0] address_a, input wire [width_a-1:0] data_a, input wire wren_a,
	output wire [width_a-1:0] q_a, input wire [widthad_b-1:0] address_b, output wire [width_b-1:0] q_b);
assign q_a = 0; assign q_b = 0;   // no module of this bench uses these forms of ram_a5.sv
endmodule

module coco_units_tb;
reg clk = 0; always #8 clk = ~clk;
integer bad_ram = 0, bad_hex = 0, bad_ff = 0, bad_lba = 0, n, i, reqs = 0, seed = 11, clears = 0;
initial n = -1;

// ---- the RAMs. The two ports never use one byte at once while it is written, as in Cassette_Write.sv
reg [8:0] aa = 0, ab = 0; reg [7:0] da = 0, db = 0; reg wa = 0, wb = 0;
wire [7:0] ua, ub, na, nb;
cass_dpram_up u_c(.clock(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(ua), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(ub));
cass_dpram    n_c(.clock(clk), .address_a(aa), .data_a(da), .wren_a(wa), .q_a(na), .address_b(ab), .data_b(db), .wren_b(wb), .q_b(nb));
// the font's contents, and its write port
reg [10:0] hw = 0, hr = 0; reg [7:0] hd = 0; reg hwe = 0;
wire [7:0] uh, nh;
cas_dpram #(8, 11, "de25/rtl/coco_font.hex") u_h(.clock_a(clk), .wren_a(hwe), .address_a(hw), .data_a(hd), .q_a(),
	.clock_b(clk), .wren_b(1'b0), .address_b(hr), .data_b(8'd0), .q_b(uh), .byteena_a(1'b1), .byteena_b(1'b1));
coco_hexram_a5 #(.FILE("de25/rtl/coco_font.hex")) n_h(.clock(clk), .wren(hwe), .wraddress(hw), .data(hd), .rdaddress(hr), .q(nh));

// ---- $FF40. As in the machine: FF40_CLK is a register of clk, high for one clock; INTRQ changes on clk's fall
reg rst_n = 0, dragon = 0, fclk = 0, fena = 0, intrq = 0; reg [7:0] din = 0;
wire [15:0] uo, no;
ff40_up u_f(.CLK(clk), .RESET_N(rst_n), .dragon(dragon), .FF40_CLK(fclk), .FF40_ENA(fena), .selected_INTRQ(intrq), .DATA_IN(din), .o(uo));
ff40_a5 n_f(.CLK(clk), .RESET_N(rst_n), .dragon(dragon), .FF40_CLK(fclk), .FF40_ENA(fena), .selected_INTRQ(intrq), .DATA_IN(din), .o(no));
always @(negedge clk) intrq <= intrq ? ($random(seed) & 7) != 0 : ($random(seed) & 15) == 0;
always @(posedge clk) begin
	fclk <= ~fclk & (($random(seed) & 3) == 0);
	if (~fclk) begin din <= $random(seed); fena <= $random(seed); dragon <= ($random(seed) & 7) == 0; end   // steady across its fall
	if (intrq & n_f.halt_en_q) clears = clears + 1;
end
always @(negedge clk) rst_n <= n >= 0 && ($random(seed) & 1023) != 0;

// ---- the disk controller: a raw image, one read per side, the side changed while the host is busy
reg ce = 0; reg [2:0] cd = 0;
always @(posedge clk) begin cd <= cd == 6 ? 3'd0 : cd + 1'd1; ce <= cd == 6; end
reg wrst = 1, wwr = 0, side = 0, mnt = 0, ack = 0, bw = 0; reg [1:0] wad = 0; reg [7:0] wdi = 0; reg [8:0] ba = 0;
wire [31:0] lba; wire srd, swr, irq;
wd1793 #(1, 1) dut(.clk_sys(clk), .ce(ce), .reset(wrst), .io_en(1'b1), .rd(1'b0), .wr(wwr), .addr(wad), .din(wdi), .dout(), .drq(), .intrq(irq),
	.busy(), .dragon(1'b0), .wp(1'b0), .size_code(3'd5), .layout(1'b0), .coco_side(side), .ready(1'b1), .img_mounted(mnt), .img_size(20'd368640),
	.prepare(), .sd_lba(lba), .sd_rd(srd), .sd_wr(swr), .sd_ack(ack), .sd_buff_addr(ba), .sd_buff_dout(8'd0), .sd_buff_din(), .sd_buff_wr(bw),
	.input_active(1'b0), .input_addr(20'd0), .input_data(8'd0), .input_wr(1'b0), .buff_addr(), .buff_read(), .buff_din(8'd0));
reg open = 0; reg [31:0] at = 0;
always @(negedge clk) begin
	if (srd & !open) begin
		open = 1; at = lba; reqs = reqs + 1;
		if (lba !== dut.lba_now) begin bad_lba = bad_lba + 1; $display("wrong block %0d, not %0d", lba, dut.lba_now); end
	end
	else if (!srd) open = 0;
	if (open && lba !== at) begin bad_lba = bad_lba + 1; $display("the block moved from %0d to %0d", at, lba); at = lba; end
end
task serve(input flip); begin
	i = 0; while (!srd && i < 20000) begin @(posedge clk); i = i + 1; end
	if (!srd) begin bad_lba = bad_lba + 1; $display("no request"); end
	repeat (30) @(posedge clk);
	if (flip) side = ~side;
	repeat (300) @(posedge clk);
	#1 ack = 1;
	for (i = 0; i < 512; i = i + 1) begin ba = i; bw = 1; @(posedge clk); #1 bw = 0; @(posedge clk); #1; end
	ack = 0; repeat (100) @(posedge clk);
end endtask
task reg_wr(input [1:0] a, input [7:0] v); begin
	@(posedge clk); #1 wad = a; wdi = v; wwr = 1; repeat (20) @(posedge clk); #1 wwr = 0; repeat (20) @(posedge clk);
end endtask

initial begin
	#1; for (i = 0; i < 512; i = i + 1) begin @(posedge clk); #1 aa = i; da = i * 7; wa = 1; end
	@(posedge clk); #1 wa = 0;
	for (i = 0; i < 2048; i = i + 1) begin #1 hr = i; @(posedge clk); #1 if (uh !== nh) bad_hex = bad_hex + 1; end
	for (n = 0; n < 100000; n = n + 1) begin
		aa = $random(seed) & 31; ab = $random(seed) & 31; da = $random(seed); db = $random(seed); wa = $random(seed); wb = $random(seed);
		if (aa == ab) ab = ab ^ 32;
		hw = $random(seed) & 31; hr = $random(seed) & 31; hd = $random(seed); hwe = $random(seed);
		if (hw == hr) hwe = 0;
		@(posedge clk); #3;
		if (ua !== na || ub !== nb) bad_ram = bad_ram + 1;
		if (uh !== nh) bad_hex = bad_hex + 1;
		if (n > 100 && uo !== no) bad_ff = bad_ff + 1;
		@(negedge clk); #3;       // INTRQ has just moved: its clear must be there before the next rising edge
		if (n > 100 && uo !== no) bad_ff = bad_ff + 1;
	end
	mnt = 1; repeat (20) @(posedge clk); mnt = 0;             // the mount's scan reads block 0 and finds no EDSK header
	serve(0); repeat (6000 * 7) @(posedge clk);
	wrst = 0; repeat (50) @(posedge clk);
	for (n = 0; n < 4; n = n + 1) begin
		side = n; reg_wr(2, 3 + n); reg_wr(0, 8'h88); serve(n >= 2);
		wrst = 1; repeat (50) @(posedge clk); wrst = 0; repeat (50) @(posedge clk);
	end
	if (bad_ram + bad_hex + bad_ff + bad_lba == 0 && reqs == 5 && clears > 100) $display("PASS %0d requests, %0d clears by INTRQ", reqs, clears);
	else $display("FAIL sector buffer %0d, font %0d, FF40 %0d, block address %0d differences; %0d requests, %0d clears", bad_ram, bad_hex, bad_ff, bad_lba, reqs, clears);
	$finish;
end
endmodule
