// SPDX-License-Identifier: GPL-3.0-or-later
// All of `emu` on one text (built once for each): a program in place of the BIOS, OSD settings, keys and sticks that change
// at fixed times, and running sums of the CPU's bus, the SDRAM pins, sound and serial lines, and the picture. pcjr_lock.sh
// compares what the two builds print. hps_io and the PLLs are stand-ins (pcjr_lock.sh); the SDRAM is a plain CL 2 memory.
`timescale 1ps/1ps
module pcjr_lock_tb;
	logic c100 = 1'b0, c50 = 1'b0, c57 = 1'b0, c57q = 1'b0, c28 = 1'b0;
	logic [1:0] ph = 2'd0;
	initial forever begin
		#5000 ph = ph + 2'd1;
		case (ph) 2'd0: begin c100 = 1'b1; c50 = 1'b1; end 2'd2: begin c100 = 1'b1; c50 = 1'b0; end default: c100 = 1'b0; endcase
	end
	initial begin #3; forever begin #8730 c57 = 1'b1; c28 = ~c28; #8730 c57 = 1'b0; end end
	initial begin #4368; forever begin #8730 c57q = 1'b1; #8730 c57q = 1'b0; end end    // the DE10's quarter period
	int locks = 0;
	wire locked = locks >= 17;         // the clock on which de25/rtl/pll.sv says so
	always @(posedge c50) if (!locked) locks <= locks + 1;

	// what the stand-in for hps_io gives the core
	logic [127:0] h_status = 128'd0;
	logic h_down = 1'b0, h_wr = 1'b0, h_kclk = 1'b1, h_kdat = 1'b1, h_gen = 1'b0, h_gwr = 1'b0;
	logic [15:0] h_index = 16'd0, h_data = 16'd0, h_ja0 = 16'd0, h_ja1 = 16'd0;
	logic [26:0] h_addr = 27'd0;
	logic [31:0] h_joy0 = 32'd0, h_joy1 = 32'd0;
	logic [9:0] h_ga = 10'd0;

	wire [12:0] a, arx, ary;
	wire [1:0] ba, sl, mix;
	wire [15:0] dq, al, ar;
	wire [7:0] r, g, b;
	wire dqml, dqmh, cke, cs, ras, cas, we, hs, vs, de, ce, txd, rts, dtr, as, clkv;
	emu dut (.CLK_50M(c50), .RESET(1'b0), .HDMI_WIDTH(12'd1280), .HDMI_HEIGHT(12'd720), .SD_MISO(1'b1), .SD_CD(1'b1),
		.DDRAM_BUSY(1'b0), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0), .UART_CTS(1'b1), .UART_RXD(1'b1), .UART_DSR(1'b1),
		.USER_IN(7'h7F), .OSD_STATUS(1'b0), .CLK_AUDIO(1'b0),
		.SDRAM_A(a), .SDRAM_BA(ba), .SDRAM_DQ(dq), .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh), .SDRAM_CKE(cke), .SDRAM_nCS(cs),
		.SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_nWE(we), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .VGA_DE(de),
		.CE_PIXEL(ce), .VGA_SL(sl), .CLK_VIDEO(clkv), .VIDEO_ARX(arx), .VIDEO_ARY(ary), .AUDIO_L(al), .AUDIO_R(ar), .AUDIO_S(as),
		.AUDIO_MIX(mix), .UART_TXD(txd), .UART_RTS(rts), .UART_DTR(dtr));

	// the chip takes a command one clock after its registers load and answers two clocks later, for one clock
	logic [7:0] mem [0:2**21-1];
	initial foreach (mem[i]) mem[i] = 8'd0;
	logic [12:0] row [4];
	logic [7:0] q1 = 8'd0, q2 = 8'd0;
	logic v1 = 1'b0, v2 = 1'b0;
	wire [20:0] key = {row[0][11:0], a[8:0]};
	int writes = 0;
	assign dq = v2 ? {8'h00, q2} : 16'hZZZZ;
	always @(posedge c50) begin
		v1 <= 1'b0; v2 <= v1; q2 <= q1;
		if (cke && !cs) case ({ras, cas, we})
			3'b011: row[ba] <= a;
			3'b101: begin q1 <= mem[key]; v1 <= 1'b1; end
			3'b100: if (!dqml) begin mem[key] <= dq[7:0]; writes++; end
			default: ;
		endcase
	end

	logic [63:0] s_cpu = 64'd1, s_ram = 64'd1, s_out = 64'd1, s_pic = 64'd1;
	function automatic logic [63:0] mixin(input logic [63:0] s, input logic [63:0] v);
		return ((s ^ v) * 64'h00000100000001B3) ^ (s >> 29);
	endfunction
	int n = 0, lit = 0, frames = 0, lines = 0, tones = 0, serial = 0, cepix = 0, credits = 0;
	logic vs0 = 1'b0, hs0 = 1'b0, tx0 = 1'b1;
	logic [15:0] al0 = 16'd0;
	int trace = 0, tn = 100;
	initial begin void'($value$plusargs("trace=%d", trace)); void'($value$plusargs("tn=%d", tn)); end
	wire [63:0] v_cpu = {2'd0, dut.cpu_address, dut.processor_status, dut.data_bus, dut.cpu_data_bus, dut.processor_ready, dut.reset_cpu,
		dut.clk_cpu, dut.interrupt_to_cpu, dut.nmi_to_cpu, dut.ioctl_wait, dut.port_b_out, 9'd0};
	wire [63:0] v_ram = {25'd0, a, ba, cke, cs, ras, cas, we, dqml, dqmh, !we ? dq : 16'd0, 1'b0};
	wire [63:0] v_out = {al, ar, as, mix, txd, rts, dtr, 26'd0};
	wire [63:0] v_pic = {arx, ary, sl, r, g, b, hs, vs, de, ce, 8'd0};
	always @(posedge c50) begin
		n <= n + 1;
		s_cpu <= mixin(s_cpu, v_cpu);
		if (dut.initilized_sdram) s_ram <= mixin(s_ram, v_ram);
		s_out <= mixin(s_out, v_out);
		if (al != al0) tones++;
		if (txd != tx0) serial++;
		al0 <= al; tx0 <= txd;
		if (trace != 0 && n >= trace && n < trace + tn) $display("T %0d cpu %h ram %h out %h", n, v_cpu, v_ram, v_out);
		if (n[15:0] == 16'hFFFF) $display("S %0d cpu %h ram %h out %h pic %h", n >> 16, s_cpu, s_ram, s_out, s_pic);
	end
	always @(posedge c57) begin
		s_pic <= mixin(s_pic, v_pic);
		if (trace != 0 && n >= trace && n < trace + tn) $display("P %0d pic %h", n, v_pic);
		if (ce && de && {r, g, b} != 24'd0) lit++;
		if (ce) cepix++;
		if (vs & ~vs0) frames++;
		if (hs & ~hs0) lines++;
		vs0 <= vs; hs0 <= hs;
	end

	// downloads, as hps_io sends them: 16 bits a strobe, and no strobe while the core says wait
	logic [7:0] rom [0:65535];
	task automatic send(input logic [15:0] index, input int bytes);
		@(negedge c50) h_index = index; h_addr = 27'd0; h_down = 1'b1;
		repeat (400) @(negedge c50);
		for (int i = 0; i < bytes; i += 2) begin
			if (index == 16'd1 && i == 16'h1000) i = 16'hFFF0;             // the program and the reset vector
			while (dut.ioctl_wait) @(negedge c50);
			h_addr = 27'(i); h_data = {rom[(i + 1) & 65535], rom[i & 65535]};
			if (index == 16'd2 && i == 16'h1CE) h_data[15:8] = 8'hD0;    // the cartridge header's segment
			h_wr = 1'b1; @(negedge c50) h_wr = 1'b0;
			repeat (4) @(negedge c50);
		end
		repeat (400) @(negedge c50);
		h_down = 1'b0;
		repeat (400) @(negedge c50);
	endtask
	task automatic key_byte(input logic [7:0] c);
		logic [10:0] f = {1'b1, ~^c, c, 1'b0};
		for (int i = 0; i < 11; i++) begin
			h_kdat = f[i]; repeat (1000) @(negedge c50);
			h_kclk = 1'b0; repeat (2000) @(negedge c50);
			h_kclk = 1'b1; repeat (1000) @(negedge c50);
		end
		h_kdat = 1'b1; repeat (3000) @(negedge c50);
	endtask

	logic [31:0] lf = 32'h1234567;
	function automatic logic [31:0] rnd(); lf = {lf[30:0], lf[31] ^ lf[21] ^ lf[1] ^ lf[0]}; return {lf[7:0], lf[31:8]} ^ (lf * 32'd2654435761); endfunction
	int splash = 0, clocks = 6000000, settings = 0;
	logic [31:0] x, y;
	initial begin
		void'($value$plusargs("n=%d", clocks));
		void'($value$plusargs("splash=%d", splash));
		$readmemh("prog.hex", rom);
		h_status[6:3] = 4'd8;                          // 640 KB
		if (splash == 0) begin
			// the option arrives after the core has seen "on", as Main sends it: the boot picture starts and stops
			repeat (2000) @(negedge c50);
			h_status[7] = 1'b1;
			repeat (90000) @(negedge c50);
			send(16'd1, 65536);
			send(16'd2, 4096);
			// the reset is asynchronous to the video clocks: never between an edge and the DE10's edge a quarter later
			@(posedge c57q) #1000 h_status[0] = 1'b1;
			repeat (300) @(posedge c57q);
			#1000 h_status[0] = 1'b0;
		end
		$display("loaded at %0d, %0d bytes written", n, writes);
		while (n < clocks) begin
			repeat (350000) @(negedge c50);
			h_gen = 1'b0; h_status[29] = 1'b0; repeat (10) @(negedge c50);
			x = rnd(); y = rnd(); settings++;
			h_status[2:1] = x[1:0]; h_status[9:8] = x[3:2]; h_status[16:14] = x[6:4];
			h_status[27:23] = x[12:8]; h_status[28] = x[13]; h_status[35:32] = x[17:14]; h_status[40] = x[18];
			h_status[39:36] = x[22:19]; h_status[49:46] = x[26:23]; h_status[52:50] = x[29:27];
			h_status[56:54] = y[0] ? 3'd0 : y[3:1]; h_status[59:57] = y[4] ? 3'd0 : y[7:5];
			h_joy0 = {26'd0, y[13:8]}; h_joy1 = {26'd0, y[19:14]}; h_ja0 = y[31:16]; h_ja1 = x[31:16];
			// gamma on only once the scan doubler is: without it the DE10's gamma has no effect and the DE25's has
			repeat (10) @(negedge c50); h_gen = x[1:0] != 2'd0;
			// "Border: Yes" three lines after the scan doubler: its switch may move one blanking edge by a pixel, once, in the
			// line it falls in, because the DE10's border block sees the new setting on that very clock (de25/NOTES.md, "Video")
			repeat (10000) @(negedge c50); h_status[29] = x[7];
			if (trace != 0) $display("setting at %0d: scale %0d, border %0d", n, x[1:0], x[7]);
			key_byte(y[30] ? 8'h1C : 8'h32); key_byte(8'hF0); key_byte(y[30] ? 8'h1C : 8'h32);
		end
		$display("ran %0d clocks: %0d rounds, %0d wrong read-backs, %0d timer ticks, %0d NMIs", n, {mem['h501], mem['h500]},
			{mem['h503], mem['h502]}, {mem['h507], mem['h506]}, {mem['h509], mem['h508]});
		$display("%0d settings, %0d memory writes, %0d lines, %0d frames, %0d lit of %0d pixels, %0d sound steps, %0d serial edges",
			settings, writes, lines, frames, lit, cepix, tones, serial);
		if (splash != 0 ? (frames > 1 && lit > 10000) : ({mem['h501], mem['h500]} > clocks / 1500000 && {mem['h503], mem['h502]} == 0 &&
			{mem['h507], mem['h506]} > 20 && {mem['h509], mem['h508]} > 2 && lit > cepix / 20 && tones > 100 && serial > 20 && frames > clocks / 600000))
			$display("DONE"); else $display("TOO LITTLE");
		$finish;
	end
	always @(posedge c50) begin h_gwr <= n[0]; if (n[0]) h_ga <= h_ga + 10'd1; end
	initial begin wait (!dut.reset_sdram); $display("SDRAM reset ended at %0d", n); wait (dut.initilized_sdram); $display("SDRAM ready at %0d", n); end
endmodule
