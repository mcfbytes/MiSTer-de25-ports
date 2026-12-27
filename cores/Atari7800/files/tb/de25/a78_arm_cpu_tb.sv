// SPDX-License-Identifier: GPL-3.0-or-later
// The core's ARM (rtl/arm_host.sv) running made-up Thumb programs out of a large image, through the call controller and the
// ARM mappers' memory system, built as the DE10's and as the DE25's. Prints each call's length in clk_arm cycles and its
// result, for tb/de25/a78_arm_cpu.sh to compare. The SDRAM is a plain clocked model; tb/de25/a78_arm_rom_tb.sv has the strict one.
`timescale 1ps/1ps
module de25_sdram_clk(input clk, output SDRAM_CLK); assign SDRAM_CLK = clk; endmodule
module altddio_out #(parameter extend_oe_disable="",intended_device_family="",invert_output="",lpm_hint="",lpm_type="",
	oe_reg="",power_up_high="",width=1) (input datain_h,datain_l,outclock,output dataout,input aclr,aset,oe,outclocken,sclr,sset);
	assign dataout = 1'b0;
endmodule

module tb;
	reg clk_arm = 0, clk_sys = 0, clk_vid = 0; int ph = 0;
	always begin #3492; ph = (ph + 1) % 20; clk_vid = (ph % 5) < 2; clk_arm = (ph % 4) < 2; clk_sys = ph < 10; end
	int KB, LAT, STALL, SEED, BLOCKS, PROGS, KIND;
	reg [7:0] rom [0:1048575];
	reg [31:0] s; function automatic [31:0] rnd(input [31:0] n); s = s * 1664525 + 1013904223; rnd = (s >> 8) % n; endfunction

	// ---- the programs: blocks of code scattered over the image, each jumping to the next; no line is met twice but by chance
	int slot [0:16383]; int nslot, used = 0;
	task h(input int a, input [15:0] v); {rom[a+1], rom[a]} = v; endtask
	task w32(input int a, input [31:0] v); {rom[a+3], rom[a+2], rom[a+1], rom[a]} = v; endtask
	int entry [0:63];
	// 7 and 8: a loop down 24 records of 64 bytes, two words of each, in any order (7) or the one that comes last second (8)
	// 0 records, words in any order; 1 LDMIA; 2 the word before; 3 a loop over a table; 4 little but jumps; 5 the last word first
	task block(input int a, input int next, input bit first, input bit last); int p, t, i, lit0, lit1, lit2; reg [2:0] o; begin
		p = a; lit0 = a + 48; lit1 = a + 52; lit2 = a + 56;
		if (first) begin h(p, 16'h46F0); p += 2; h(p, 16'h4E00 | ((lit2 - ((p & ~3) + 4)) >> 2)); p += 2; h(p, 16'h2700); p += 2; end
		t = KIND == 6 ? rnd(6) : KIND; if (t == 5 && KIND == 6) t = 7; o = 3'(rnd(8));
		if (t != 4) begin h(p, 16'h4900 | ((lit0 - ((p & ~3) + 4)) >> 2)); p += 2; end               // LDR r1,=table
		case (t)
			0: begin for (i = 0; i < 3; i++) begin h(p, 16'h680A | (rnd(8) << 6)); p += 2; h(p, 16'h18BF); p += 2; end end   // LDR r2,[r1,#]; ADD r7,r7,r2
			1: begin h(p, 16'hC93C); p += 2; h(p, 16'h18BF); p += 2; h(p, 16'h197F); p += 2; end    // LDMIA r1!,{r2-r5}
			2: begin h(p, 16'h684A); p += 2; h(p, 16'h680B); p += 2; h(p, 16'h18BF); p += 2; h(p, 16'h18FF); p += 2; end     // [r1,#4], [r1]
			3: begin h(p, 16'h2400 | (4 + rnd(12))); p += 2; h(p, 16'hC904); p += 2; h(p, 16'h18BF); p += 2; h(p, 16'h3C01); p += 2;
				h(p, 16'hD1FB); p += 2; end                                                           // LDMIA r1!,{r2}; ADD; SUB r4,#1; BNE
			5: begin h(p, 16'h680A | (o << 6)); p += 2; o = o + 3'd5; h(p, 16'h680B | (o << 6)); p += 2; h(p, 16'h18BF); p += 2; h(p, 16'h18FF); p += 2; end
			7, 8: begin h(p, 16'h2418); p += 2; h(p, 16'h680A | (o << 6)); p += 2; o = t == 8 ? o + 3'd5 : 3'(rnd(8)); h(p, 16'h680B | (o << 6)); p += 2;
				h(p, 16'h18BF); p += 2; h(p, 16'h18FF); p += 2; h(p, 16'h3140); p += 2; h(p, 16'h3C01); p += 2; h(p, 16'hD1F8); p += 2; end
			default: begin h(p, 16'h3701); p += 2; end                                                // ADD r7,#1
		endcase
		if (rnd(4) == 0) begin h(p, 16'h6077); p += 2; end                                           // STR r7,[r6,#4]
		if (last) begin h(p, 16'h6037); p += 2; h(p, 16'h4740); p += 2; end                          // STR r7,[r6]; BX r8
		else begin h(p, 16'h4900 | ((lit1 - ((p & ~3) + 4)) >> 2)); p += 2; h(p, 16'h4708); p += 2; end   // LDR r1,=next; BX r1
		if (p > lit0) $fatal(1, "a block too long");
		w32(lit0, t == 7 || t == 8 ? rnd(KB * 32 - 64) * 32 : t == 0 || t == 2 || t == 5 ? rnd(KB * 32 - 8) * 32 : rnd(KB * 256 - 64) * 4); w32(lit1, next | 1); w32(lit2, 32'h40000100);
	end endtask
	int i, j, k, a0, a1;
	task build; begin
		for (i = 0; i < 1048576; i++) begin s = s * 1664525 + 1013904223; rom[i] = s[23:16]; end
		nslot = KB * 16 - 1; for (i = 0; i < nslot; i++) slot[i] = i;
		for (i = nslot - 1; i > 0; i--) begin j = rnd(i + 1); k = slot[i]; slot[i] = slot[j]; slot[j] = k; end
		for (i = 0; i < PROGS; i++) begin a0 = slot[used] * 64; used++; entry[i] = a0;
			for (j = 0; j < BLOCKS; j++) begin a1 = slot[used] * 64; used++; block(a0, a1, j == 0, j == BLOCKS - 1); a0 = a1; end end
	end endtask

	reg go = 0;
	reg reset_arm = 1, mapper_reset = 1, load_start = 0, load_end = 0, call_request = 0; reg [31:0] call_entry = 0;
	wire shadow_ready, call_ready, call_busy, call_done, halt_req, halted;
	wire mem_req, mem_ready, mem_abort, mem_write, mem_fetch; wire [31:0] mem_addr, mem_wdata, mem_rdata; wire [1:0] mem_size; wire [3:0] mem_wstrb;
	wire st_req, st_write, st_ready, st_commit; wire [5:0] st_index; wire [31:0] st_wdata, st_rdata;
	wire ram_en, ram_write, ram_acc; wire [14:0] ram_addr; wire [31:0] ram_wdata, ram_rdata; wire [3:0] ram_wstrb;
	wire [28:0] da; wire [63:0] dd, ddo; wire [7:0] dbe, dl; wire dreq, drnw, dack, drv, dto;
	reg sample_request = 0; reg [24:0] sample_addr = 0; wire sample_busy, sample_done, sample_ready; wire [7:0] sample_data;
	wire ln_req, ln_tog; wire [19:2] ln_addr; wire [5:0] ln_ord; wire [31:0] ln_w0, ln_w1;
	arm_mapper_subsystem dut(.clk_sys(clk_sys), .reset_sys(reset_arm), .pal(1'b0), .ddr_timeout(dto), .mapper_reset(mapper_reset),
		.load_start(load_start), .load_addr(25'd0), .load_valid(1'b0), .load_end(load_end), .load_size(KB * 1024), .load_data(8'd0), .load_wait(),
`ifdef MISTER_DE25
		.rom_store_en(1'b1), .ln_req(ln_req), .ln_addr(ln_addr),.ln_ord(ln_ord), .ln_tog(ln_tog), .ln_w0(ln_w0), .ln_w1(ln_w1),
`endif
		.clk_arm(clk_arm), .reset_arm(reset_arm), .shadow_ready(shadow_ready), .mapper_ram_size(16'd32768), .dma_request(1'b0), .dma_fill(1'b0),
		.dma_source(25'd0), .dma_dest(17'd0), .dma_count(18'd0), .dma_value(8'd0), .dma_ready(), .dma_busy(), .dma_done(),
		.sample_request(sample_request), .sample_addr(sample_addr), .sample_ready(sample_ready), .sample_busy(sample_busy), .sample_done(sample_done),
		.sample_data(sample_data), .call_request(call_request), .call_entry(call_entry), .call_stack(32'h40001FB4), .call_thumb(1'b1),
		.audio_counter0(0), .audio_counter1(0), .audio_counter2(0), .audio_frequency0(0), .audio_frequency1(0), .audio_frequency2(0),
		.call_ready(call_ready), .call_busy(call_busy), .call_done(call_done), .audio_counter0_return(), .audio_counter1_return(),
		.audio_counter2_return(), .audio_frequency0_return(), .audio_frequency1_return(), .audio_frequency2_return(), .cpu_halted(halted),
		.ram_en(ram_en), .ram_write(ram_write), .ram_addr(ram_addr), .ram_wdata(ram_wdata), .ram_wstrb(ram_wstrb), .ram_accepted(ram_acc),
		.ram_rdata(ram_rdata), .ddr_addr(da), .ddr_din(dd), .ddr_be(dbe), .ddr_len(dl), .ddr_req(dreq), .ddr_rnw(drnw), .ddr_ack(dack),
		.ddr_dout(ddo), .ddr_rvalid(drv), .halt_req(halt_req), .mem_ce(ce), .mem_req(mem_req), .mem_ready(mem_ready), .mem_abort(mem_abort),
		.mem_addr(mem_addr), .mem_write(mem_write), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_size(mem_size), .mem_wstrb(mem_wstrb),
		.mem_fetch(mem_fetch), .state_req(st_req), .state_write(st_write), .state_index(st_index), .state_wdata(st_wdata), .state_rdata(st_rdata),
		.state_ready(st_ready), .state_commit(st_commit));
	arm_host cpu(.clk_arm(clk_arm), .reset_arm(reset_arm), .ce(ce), .halt_req(halt_req), .halted(halted), .mem_req(mem_req), .mem_ready(mem_ready),
		.mem_abort(mem_abort), .mem_addr(mem_addr), .mem_write(mem_write), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_size(mem_size),
		.mem_wstrb(mem_wstrb), .mem_seq(), .mem_fetch(mem_fetch), .mem_privileged(), .mem_lock(), .retire(), .state_req(st_req), .state_write(st_write),
		.state_index(st_index), .state_wdata(st_wdata), .state_rdata(st_rdata), .state_ready(st_ready), .state_commit(st_commit));
	cart_ram_tdp ram(.clk_sys(clk_sys), .mapper_en(1'b1), .mapper_write(1'b0), .mapper_addr(17'h100), .mapper_wdata(8'd0), .mapper_rdata(),
		.clk_arm(clk_arm), .arm_en(ram_en), .arm_write(ram_write), .arm_addr(ram_addr), .arm_wdata(ram_wdata), .arm_wstrb(ram_wstrb),
		.arm_rdata(ram_rdata), .arm_accepted(ram_acc), .mapper_word_rdata(result));
	wire [31:0] result;
	// +PAUSE=1: the console stops and goes on, 1 to 16 clk_sys at a time
	int PAUSE; reg ce = 1; reg [31:0] ps = 3; int pl = 0; initial if (!$value$plusargs("PAUSE=%d", PAUSE)) PAUSE = 0;
	always @(posedge clk_sys) if (PAUSE != 0 && go) begin if (pl > 0) pl <= pl - 1; else begin ps = ps * 1664525 + 1013904223; pl <= int'(ps[27:24]); ce <= ~ce | halt_req; end end

	// ---- DDR: the first beat LAT ps after the command, one beat a clock; 1 read in 64 waits STALL ps more
	wire [7:0] BC; wire [28:0] AD; wire RD; reg [63:0] DOUT = 0; reg DR = 0;
	ddram br(.clk(clk_arm), .reset(reset_arm), .DDRAM_CLK(), .DDRAM_BUSY(1'b0), .DDRAM_BURSTCNT(BC), .DDRAM_ADDR(AD), .DDRAM_DOUT(DOUT),
		.DDRAM_DOUT_READY(DR), .DDRAM_RD(RD), .DDRAM_DIN(), .DDRAM_BE(), .DDRAM_WE(), .ch1_addr(da), .ch1_din(dd), .ch1_be(dbe), .ch1_len(dl),
		.ch1_req(dreq), .ch1_rnw(drnw), .ch1_ack(dack), .ch1_dout(ddo), .ch1_rvalid(drv), .ch2_addr(29'd0), .ch2_din(64'd0), .ch2_be(8'd0),
		.ch2_len(8'd1), .ch2_req(1'b0), .ch2_rnw(1'b1), .ch2_ack(), .ch2_dout(), .ch2_rvalid(), .ch1_timeout(dto), .ch2_timeout());
	int left = 0, reads = 0, b; int wait_c = 0; reg [19:0] ba; reg [31:0] z = 99;
	always @(posedge clk_arm) begin
		DR <= 0;
		if (RD) begin reads <= reads + 1; ba <= {AD[16:0], 3'd0}; left <= BC; z = z * 1664525 + 1013904223;
			wait_c <= (LAT + (z[23:18] == 0 ? STALL : 0) + 13967) / 13968 - 1; end
		else if (wait_c > 0) wait_c <= wait_c - 1;
		else if (left > 0) begin DR <= 1; for (b = 0; b < 8; b++) DOUT[b*8 +: 8] <= rom[ba + 20'(b)]; ba <= ba + 20'd8; left <= left - 1; end
	end

`ifdef MISTER_DE25
	// ---- the SDRAM: data stands at the third clock after READ leaves, as in tb/de25/a78_console_tb.sv; the 6507 is held
	wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire we, ras, cas; reg init = 1; reg [15:0] m [0:524287];
	reg [9:0] row [0:3]; reg [15:0] d1, q; int refs = 0;
	sdram #(.INIT_WAIT(14'd100)) sd(.SDRAM_DQ(DQ), .SDRAM_A(A), .SDRAM_BA(BA), .SDRAM_nWE(we), .SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CLK(),
		.SDRAM_DQML(), .SDRAM_DQMH(), .SDRAM_nCS(), .SDRAM_CKE(), .init(init), .clk(clk_vid), .clk_ph(1'b0), .ref_slot(1'b0), .ref_any(1'b0),
		.idle(), .ln_en(1'b1), .ln_stop(1'b0), .quiet(1'b1), .ln_req(ln_req), .ln_addr(ln_addr),.ln_ord(ln_ord), .ln_tog(ln_tog), .ln_w0(ln_w0), .ln_w1(ln_w1),
		.ch0_addr(25'd0), .ch0_rd(1'b0), .ch0_wr(1'b0), .ch0_din(8'd0), .ch0_dout(), .ch0_busy());
	assign DQ = q;
	always @(posedge clk_vid) begin
		if ({ras, cas, we} == 3'b011) row[BA] <= A[9:0];
		if ({ras, cas, we} == 3'b001) refs <= refs + 1;
		d1 <= {ras, cas, we} == 3'b101 ? m[{row[BA], A[8:0]}] : 16'hDEAD; q <= d1;
	end
	int lost = 0; always @(posedge clk_arm) if (dut.memory.rom_store.rx && !dut.memory.rom_store.drop && dut.memory.rom_store.st != 3'd4) lost++;
`endif

	int cyc = 0, t0, c, bad = 0, srd = 0;
	always @(posedge clk_arm) begin cyc <= cyc + 1; if (cyc - t0 > 2000000) begin $display("STUCK at %h", mem_addr); $finish; end end
	// every word the ARM is given out of the ROM, and no abort
	wire [31:0] want = {rom[{mem_addr[19:2], 2'd3}], rom[{mem_addr[19:2], 2'd2}], rom[{mem_addr[19:2], 2'd1}], rom[{mem_addr[19:2], 2'd0}]};
	always @(posedge clk_arm) if (go && mem_req && mem_ready && ce && mem_addr[31:28] != 4'hF && (mem_abort || (!mem_write && mem_addr < KB * 1024 && mem_rdata !== want))) begin
		bad <= bad + 1; if (bad < 3) $display("  %0t: %h given %h, not %h, abort %b, fetch %b", $time, mem_addr, mem_rdata, want, mem_abort, mem_fetch); end
	always @(posedge clk_sys) begin   // digital audio, a byte every 50 us
		sample_request <= go && !sample_busy && !sample_request && cyc % 3580 < 5;
		if (sample_request) sample_addr <= 25'((sample_addr + 3) % (KB * 1024));
		if (sample_done) begin srd <= srd + 1; if (sample_data !== rom[(sample_addr + KB * 1024 - 3) % (KB * 1024)]) bad <= bad + 1; end
	end
	initial begin
		if (!$value$plusargs("KB=%d", KB)) KB = 512; if (!$value$plusargs("LAT=%d", LAT)) LAT = 172000; if (!$value$plusargs("STALL=%d", STALL)) STALL = 0;
		if (!$value$plusargs("seed=%d", SEED)) SEED = 1; if (!$value$plusargs("KIND=%d", KIND)) KIND = 6;
		if (!$value$plusargs("BLOCKS=%d", BLOCKS)) BLOCKS = 150; if (!$value$plusargs("PROGS=%d", PROGS)) PROGS = 12;
		s = SEED * 7919; t0 = 0; build;
`ifdef MISTER_DE25
		for (i = 0; i < 524288; i++) m[i] = {rom[2*i+1], rom[2*i]};
		repeat (20) @(posedge clk_sys); init = 0; repeat (200) @(posedge clk_sys);
`endif
		repeat (10) @(posedge clk_sys); #1 reset_arm = 0; repeat (5) @(posedge clk_sys); #1 load_start = 1; @(posedge clk_sys); #1 load_start = 0;
		repeat (5) @(posedge clk_sys); #1 load_end = 1; @(posedge clk_sys); #1 load_end = 0; wait (shadow_ready); repeat (200) @(posedge clk_sys);
`ifdef MISTER_DE25
		wait (dut.memory.rom_store.filled);
`endif
		#1 mapper_reset = 0; go = 1; repeat (20) @(posedge clk_sys);
		// every program three times: a part of the ROM not seen before, then the same again
		for (c = 0; c < PROGS * 3; c++) begin
			wait (call_ready); @(posedge clk_sys); #1 call_entry = entry[c / 3]; call_request = 1; @(posedge clk_sys); #1 call_request = 0; t0 = cyc;
			while (!call_done) @(posedge clk_sys);
			$display("CALL %0d %0d", c % 3 == 0 ? 0 : 1, cyc - t0); #1; repeat (5) @(posedge clk_sys); $display("RESULT %h", result);
			repeat (300) @(posedge clk_sys); t0 = cyc;
		end
`ifdef MISTER_DE25
		$display("SDRAM %0d refreshes, %0d words lost", refs, lost); if (lost != 0) bad = bad + 1;
`endif
		if (srd < 10) bad = bad + 1; $display("END bad %0d ddr reads %0d samples %0d", bad, reads, srd); $finish;
	end
endmodule
