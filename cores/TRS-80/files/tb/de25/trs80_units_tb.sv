// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/trs80_units.sh: one of three benches, chosen by its macro. Inputs change on the falling edge.
`timescale 1ns/1ps
`ifdef TB_RAM
module tb_ram;
reg clk = 0;
always #5 clk = ~clk;
reg        wa = 0, wb = 0;
reg  [9:0] aa = 0, ab = 0;
reg  [7:0] da = 0, db = 0;
wire [7:0] qa, qb, ra, rb;
dpram      #(.DATA(8), .ADDR(10)) dut(.a_clk(clk), .a_wr(wa), .a_addr(aa), .a_din(da), .a_dout(qa), .b_clk(clk), .b_wr(wb), .b_addr(ab), .b_din(db), .b_dout(qb));
dpram_de10 #(.DATA(8), .ADDR(10)) up (.a_clk(clk), .a_wr(wa), .a_addr(aa), .a_din(da), .a_dout(ra), .b_clk(clk), .b_wr(wb), .b_addr(ab), .b_din(db), .b_dout(rb));
integer n, errors = 0;
initial begin
	for (n = 0; n < 400000; n = n + 1) begin
		@(negedge clk);
		if (n > 1030) begin
			if (qa !== ra) begin errors = errors + 1; if (errors < 9) $display("FAIL a %h: %h, wanted %h", aa, qa, ra); end
			if (qb !== rb) begin errors = errors + 1; if (errors < 9) $display("FAIL b %h: %h, wanted %h", ab, qb, rb); end
		end
		if (n < 1024) begin wa = 1; aa = n[9:0]; da = 8'($random); wb = 0; end
		else begin
			wa = ($random & 1) == 0; wb = ($random & 3) == 0;
			aa = 10'($random & 7);   ab = 10'($random & 7);          // eight words: the ports meet all the time
			da = 8'($random);        db = 8'($random);
			if (wa && wb && aa == ab) wb = 0;                        // two writers of one word: undefined on both boards
		end
	end
	$display("END ram, %0d errors", errors);
	$finish;
end
endmodule
`endif

`ifdef TB_LOAD
module tb_load;
reg clk = 0;
always #5 clk = ~clk;
integer      errors = 0, seed, div, k, i, wrote, ran, limit;
reg          reset = 1, m1 = 1, dl = 0, wr = 0, wr0 = 0;
reg   [15:0] index = 0;
reg   [23:0] addr = 0;
reg    [7:0] dout = 0, din = 0, mem [0:65535], file [0:31];
wire         hold, lwr, ldl, go;
wire  [15:0] la, ea;
wire   [7:0] ld;
cmd_loader u(.clock(clk), .reset(reset), .cpum1(m1), .erase_mem(1'b0), .ioctl_download(dl), .ioctl_index(index), .ioctl_wr(wr),
	.ioctl_dout(dout), .ioctl_addr(addr), .ioctl_wait(hold), .loader_wr(lwr), .loader_download(ldl), .loader_addr(la), .loader_data(ld),
	.loader_din(din), .execute_addr(ea), .execute_enable(go), .execute_method(2'b00), .exec_stack(16'h4288));
integer ph = 0;
always @(posedge clk) begin
	din <= mem[la];
	if (lwr) begin mem[la] <= ld; wrote = wrote + 1; end
	if (go) ran = ran + 1;
	ph <= (ph + 1) % (7 * div);
	if (!ldl) m1 <= ph >= 2 * div;                                   // low for two T states of seven; the CPU stops while loading
end
// a link word as lw_link_seq gives it: one strobe, then five clocks in a row with the wait low
task word(input data, input [7:0] b, input first);
	begin
		@(negedge clk);
		if (data) begin dout = b; if (!first) addr = addr + 1; wr0 = 1; end
		@(negedge clk); wr = wr0; wr0 = 0;
		i = 0; limit = 0;
		while (i < 5 && limit < 20000) begin @(negedge clk); wr = 0; i = hold ? 0 : i + 1; limit = limit + 1; end
		if (limit >= 20000) begin errors = errors + 1; $display("FAIL the host waits for ever at byte %0d", addr); end
	end
endtask
task send(input [15:0] ix, input integer n);
	begin
		wrote = 0; ran = 0; index = ix; addr = 0; dl = 1;
		word(0, 0, 0);
		for (k = 0; k < n; k = k + 1) word(1, file[k], k == 0);
		repeat (4) @(negedge clk);
		dl = 0;
		repeat (400) @(negedge clk);
	end
endtask
task want(input [15:0] a, input [7:0] b);
	if (mem[a] !== b) begin
		errors = errors + 1;
		if (errors < 9) $display("FAIL seed %0d, clock %0d: %h is %h, wanted %h", seed, div, a, mem[a], b);
	end
endtask
initial begin
	div = 24;
	for (seed = 0; seed < 400; seed = seed + 1) begin
		div = seed[0] ? 24 : 2;
		reset = 1; repeat (3) @(negedge clk); reset = 0;
		repeat ($urandom % 200) @(negedge clk);
		for (k = 0; k < 65536; k = k + 1) mem[k] = 8'h55;
		{mem[16'h40A5], mem[16'h40A4], mem[16'h40B2], mem[16'h40B1]} = 32'h42E9FF00;
		file[0:11] = '{8'hFF, 8'h34, 8'h12, 8'h0A, 8'h00, 8'hB2, 8'h22, 8'h41, 8'h22, 8'h00, 8'h00, 8'h00};   // 10 PRINT "A"
		send(16'h0042, 12);
		want(16'h42EB, 8'h0A); want(16'h42EC, 8'h00); want(16'h42ED, 8'hB2); want(16'h42EE, 8'h22);
		want(16'h42EF, 8'h41); want(16'h42F0, 8'h22); want(16'h42F1, 8'h00);
		if (ldl) begin errors = errors + 1; $display("FAIL the CPU is still held"); end
		file[0:10] = '{8'h01, 8'h05, 8'h00, 8'h70, 8'hC3, 8'h01, 8'h70, 8'h02, 8'h02, 8'h34, 8'h70};
		repeat ($urandom % 200) @(negedge clk);
		send(16'h0002, 11);
		want(16'h7000, 8'hC3); want(16'h7001, 8'h01); want(16'h7002, 8'h70);
		if (ea !== 16'h7034 || ran != 1 || ldl) begin errors = errors + 1; $display("FAIL seed %0d: start at %h, %0d times", seed, ea, ran); end
	end
	$display("END load, %0d errors", errors);
	$finish;
end
endmodule
`endif

`ifdef TB_DISK
module tb_disk;
reg clk = 0;
always #5 clk = ~clk;
integer      errors = 0, asks = 0, n, i, c = 0;
reg          late = 0, away = 0, rst_n = 0, en = 0, sel = 0, rd = 1, wr = 1, ack = 0, stb = 0;
reg    [1:0] ca = 0;
reg    [7:0] cd = 0, hd = 0;
reg    [3:0] mnt = 0;
reg    [8:0] ha = 0;
wire   [7:0] q, hq;
wire  [31:0] lba;
wire   [3:0] sr, sw;
wire         irq, drq;
fdc1771 u(.clk_sys(clk), .clk_cpu(en), .clk_div(8'd1), .floppy_drive(away ? 4'b1111 : 4'b1110), .floppy_side(1'b1), .floppy_reset(rst_n), .motor_on(1'b1),
	.spt9(1'b0), .irq(irq), .drq(drq), .cpu_addr(ca), .cpu_sel(sel), .cpu_rd(rd), .cpu_wr(wr), .cpu_din(cd), .cpu_dout(q), .img_mounted(mnt),
	.img_wp(4'd0), .img_size(32'd102400), .sd_lba(lba), .sd_rd(sr), .sd_wr(sw), .sd_ack(ack), .sd_buff_addr(ha), .sd_dout(hd), .sd_din(hq),
	.sd_dout_strobe(stb), .fdc_new_command(), .cmd_out(), .track_out(), .sector_out(), .data_in_out(), .status_out(), .spare_out(),
	.UI_floppy_ready(), .UI_floppy_read(), .UI_floppy_write());
always @(negedge clk) begin c = (c == 23) ? 0 : c + 1; en = c == 0; end
function [7:0] disk(input [31:0] block, input [8:0] a);
	disk = 8'(block * 8'd29) ^ a[7:0] ^ {7'd0, a[8]};
endfunction
// the host: the address must hold from the request to the end of the acknowledge
reg [31:0] block;
initial forever begin
	@(negedge clk);
	if (sr[0] || sw[0]) begin
		block = lba; asks = asks + 1; n = sw[0];
		for (i = 0; i < 3000; i = i + 1) begin @(negedge clk); moved(); end
		ack = 1;
		for (i = 0; i < 4096; i = i + 1) begin
			@(negedge clk);
			ha = i[11:3]; hd = disk(block, ha); stb = (n == 0) && i[2:0] == 4;
			moved();
		end
		stb = 0;
		if (late) begin while (c != 12) @(negedge clk); away = 1; end    // no drive selected, half-way between two clk_cpu ticks
		ack = 0;
		repeat (3) @(negedge clk);
	end
end
reg told = 0;
task moved;
	if (lba !== block && !told) begin told = 1; errors = errors + 1; $display("FAIL the block address moved from %0d to %0d under a request", block, lba); end
endtask
task put(input [1:0] a, input [7:0] d);
	begin @(negedge clk); ca = a; cd = d; wr = 0; sel = 1; repeat (20) @(negedge clk); sel = 0; wr = 1; repeat (100) @(negedge clk); end
endtask
// a whole sector through the data register: 256 bytes of the sector the registers name now
task take(input [7:0] sector);
	integer k, w, bad;
	begin
		bad = 0;
		for (k = 0; k < 256; k = k + 1) begin
			w = 0;
			while (!drq && w < 400000) begin @(negedge clk); w = w + 1; end
			if (!drq) begin bad = bad + 1; k = 256; end
			else begin
				ca = 3; rd = 0; sel = 1; repeat (10) @(negedge clk);
				if (q !== disk({25'd0, sector[7:1]}, {sector[0], k[7:0]})) bad = bad + 1;
				sel = 0; rd = 1; repeat (10) @(negedge clk);
			end
		end
		if (bad != 0) begin errors = errors + 1; $display("FAIL sector %0d: %0d bytes wrong or missing", sector, bad); end
	end
endtask
// deselect at the end of the acknowledge, select again a little later, and stop the old command
task back;
	begin late = 1; wait (!ack); late = 0; repeat (200) @(negedge clk); away = 0; put(2'd0, 8'hD0); end
endtask
task give;
	integer k;
	for (k = 0; k < 256; k = k + 1) begin
		wait (drq);
		put(2'd3, 8'(k));
	end
endtask
initial begin
	repeat (100) @(negedge clk);
	rst_n = 1; mnt = 1; repeat (4) @(negedge clk); mnt = 0;
	repeat (800000) @(negedge clk);                                  // the motor
	put(2'd2, 8'd2); put(2'd0, 8'h88); take(8'd2);                   // a plain read
	repeat (5000) @(negedge clk);
	put(2'd2, 8'd3); put(2'd0, 8'h88); wait (sr[0]);
	repeat (500) @(negedge clk); put(2'd2, 8'd9); take(8'd9);        // the sector register changes under the request
	repeat (5000) @(negedge clk);
	put(2'd2, 8'd3); put(2'd0, 8'h88); wait (ack);
	put(2'd0, 8'hD0); put(2'd2, 8'd8); put(2'd0, 8'h88); take(8'd8); // the command is replaced while its block comes
	repeat (5000) @(negedge clk);
	put(2'd2, 8'd5); put(2'd0, 8'hA8); give(); wait (sw[0]); wait (ack);
	put(2'd0, 8'hD0); put(2'd2, 8'd1); put(2'd0, 8'h88); take(8'd1); // and while a write is on its way
	repeat (5000) @(negedge clk);
	put(2'd2, 8'd4); put(2'd0, 8'h88); wait (ack);
	back(); put(2'd2, 8'd6); put(2'd0, 8'h88); take(8'd6);           // the drive is deselected as a read's block ends
	repeat (5000) @(negedge clk);
	put(2'd2, 8'd5); put(2'd0, 8'hA8); give(); wait (sw[0]); wait (ack);
	put(2'd0, 8'hD0); put(2'd2, 8'd1); put(2'd0, 8'h88);
	back(); put(2'd2, 8'd7); put(2'd0, 8'h88); take(8'd7);           // and as a write's ends, with a read waiting
	$display("END disk, %0d requests, %0d errors", asks, errors);
	$finish;
end
initial begin #400_000_000; $display("FAIL the disk bench hangs"); $display("END disk, 1 errors"); $finish; end
endmodule
`endif
