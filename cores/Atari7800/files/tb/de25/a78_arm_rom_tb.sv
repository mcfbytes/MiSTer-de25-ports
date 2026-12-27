// SPDX-License-Identifier: GPL-3.0-or-later
// The ARM mappers' memory system under a stand-in for the ARM's bus, built as the DE10's and as the DE25's, there with the
// core's SDRAM controller, a strict chip model and the console's own reads. Prints each call's length in clk_arm cycles for
// tb/de25/a78_arm_rom.sh to compare, and checks every byte read.
`timescale 1ps/1ps
module tb;
	// 20 steps of 3492 ps are one clk_sys, 4 clk_vid and 5 clk_arm; all rise together
	reg clk_arm=0, clk_sys=0, clk_vid=0; integer n=0;
	always begin #3492; n=(n+1)%20; clk_arm<=(n%4)<2; clk_vid<=(n%5)<2; clk_sys<=n<10; end

	integer KB, LAT, CALLS, WS, SCENE, STALL, KIND, MIX, ks; reg [31:0] seed;
	reg [7:0] rom [0:1048575];
	function [31:0] nx(input [31:0] v); nx = v*1664525 + 1013904223; endfunction

	reg reset_arm=1, mapper_reset=1, load_start=0, load_end=0; reg [31:0] load_size=0; wire shadow_ready;
	reg dma_request=0; reg [24:0] dma_source=0; reg [16:0] dma_dest=0; reg [17:0] dma_count=0; wire dma_ready, dma_busy, dma_done;
	reg sample_request=0; reg [24:0] sample_addr=0; wire sample_ready, sample_busy, sample_done; wire [7:0] sample_data;
	reg mem_req=0, mem_write=0, mem_fetch=0; reg [31:0] mem_addr=0, mem_wdata=0; reg [1:0] mem_size=2; reg [3:0] mem_wstrb=0;
	wire mem_ready, mem_abort; wire [31:0] mem_rdata;
	wire ram_en, ram_write, ram_acc; wire [14:0] ram_addr; wire [31:0] ram_wdata, ram_rdata; wire [3:0] ram_wstrb;
	wire [28:0] da; wire [63:0] dd, ddo; wire [7:0] dbe, dl; wire dreq, drnw, dack, drv, dto;

	wire ln_req, ln_tog; wire [19:2] ln_addr; wire [5:0] ln_ord; wire [31:0] ln_w0, ln_w1;
	arm_mapper_memory dut(.clk_sys(clk_sys),.reset_sys(reset_arm),.load_start(load_start),.load_addr(25'd0),.load_valid(1'b0),
		.load_end(load_end),.load_size(load_size),.load_data(8'd0),.load_wait(),.clk_arm(clk_arm),.pal(1'b0),.ddr_timeout(dto),
		.reset_arm(reset_arm),.mapper_reset(mapper_reset),.shadow_ready(shadow_ready),.mapper_ram_size(16'd32768),
`ifdef MISTER_DE25
		.rom_store_en(1'b1),.ln_req(ln_req),.ln_addr(ln_addr),.ln_ord(ln_ord),.ln_tog(ln_tog),.ln_w0(ln_w0),.ln_w1(ln_w1),
`endif
		.dma_request(dma_request),.dma_fill(1'b0),.dma_source(dma_source),.dma_dest(dma_dest),.dma_count(dma_count),.dma_value(8'd0),
		.dma_ready(dma_ready),.dma_busy(dma_busy),.dma_done(dma_done),.sample_request(sample_request),.sample_addr(sample_addr),
		.sample_ready(sample_ready),.sample_busy(sample_busy),.sample_done(sample_done),.sample_data(sample_data),.mem_ce(1'b1),
		.mem_req(mem_req),.mem_addr(mem_addr),.mem_write(mem_write),.mem_wdata(mem_wdata),.mem_size(mem_size),.mem_wstrb(mem_wstrb),
		.mem_fetch(mem_fetch),.mem_ready(mem_ready),.mem_abort(mem_abort),.mem_rdata(mem_rdata),.return_fetch(),
		.ram_en(ram_en),.ram_write(ram_write),.ram_addr(ram_addr),.ram_wdata(ram_wdata),.ram_wstrb(ram_wstrb),.ram_accepted(ram_acc),
		.ram_rdata(ram_rdata),.ddr_addr(da),.ddr_din(dd),.ddr_be(dbe),.ddr_len(dl),.ddr_req(dreq),.ddr_rnw(drnw),.ddr_ack(dack),
		.ddr_dout(ddo),.ddr_rvalid(drv));
	cart_ram_tdp ram(.clk_sys(clk_sys),.mapper_en(1'b0),.mapper_write(1'b0),.mapper_addr(17'd0),.mapper_wdata(8'd0),.mapper_rdata(),
		.clk_arm(clk_arm),.arm_en(ram_en),.arm_write(ram_write),.arm_addr(ram_addr),.arm_wdata(ram_wdata),.arm_wstrb(ram_wstrb),
		.arm_rdata(ram_rdata),.arm_accepted(ram_acc),.mapper_word_rdata());
	wire [7:0] BC, BE; wire [28:0] AD; wire RD, WE; wire [63:0] DIN; reg [63:0] DOUT=0; reg DR=0, busy=0;
	ddram br(.clk(clk_arm),.reset(reset_arm),.DDRAM_CLK(),.DDRAM_BUSY(busy),.DDRAM_BURSTCNT(BC),.DDRAM_ADDR(AD),.DDRAM_DOUT(DOUT),
		.DDRAM_DOUT_READY(DR),.DDRAM_RD(RD),.DDRAM_DIN(DIN),.DDRAM_BE(BE),.DDRAM_WE(WE),
		.ch1_addr(da),.ch1_din(dd),.ch1_be(dbe),.ch1_len(dl),.ch1_req(dreq),.ch1_rnw(drnw),.ch1_ack(dack),.ch1_dout(ddo),.ch1_rvalid(drv),
		.ch2_addr(29'd0),.ch2_din(64'd0),.ch2_be(8'd0),.ch2_len(8'd1),.ch2_req(1'b0),.ch2_rnw(1'b1),.ch2_ack(),.ch2_dout(),.ch2_rvalid(),
		.ch1_timeout(dto),.ch2_timeout());
	// the port: the first beat LAT ps after the command, one beat a clock; 1 read in 64 waits STALL ps more (the scaler)
	// +LOSE=n: one read in n stops part way, for the bridge to give up and the reader to ask again
	reg go=0; integer reads=0, lost=0, beats, stop, j, LOSE; initial if(!$value$plusargs("LOSE=%d",LOSE)) LOSE=0; reg [19:0] ba; reg [31:0] z=99;
	always @(posedge clk_arm) if (RD && !busy) begin
		reads=reads+1; ba={AD[16:0],3'd0}; beats=BC; z=nx(z); stop=0; if (LOSE!=0 && go && z[30:8]%LOSE==0) begin stop=1+z[7:0]%BC; lost=lost+1; end
		fork begin #(LAT + ((z[23:18]==0) ? STALL : 0)); while (beats>stop) begin @(posedge clk_arm); #500; DR=1;
			for (j=0;j<8;j=j+1) DOUT[j*8+:8]=rom[ba+j]; ba=ba+8; beats=beats-1; end @(posedge clk_arm); #500; DR=0; end join_none
	end

	reg in_call=0; integer crd=0, cbad=0;
`ifdef MISTER_DE25
	// the image in the SDRAM, its copy for the ARM, and the 6507: held on one read by a call, else reading at random
	reg [24:0] ad=0; reg crq=0, slot=0, quiet=0; wire [7:0] q; wire cx, idle; reg init=1;
	reg ph_c=0; always @(posedge clk_vid) #13000 ph_c=1; always @(posedge ph_c) #8000 ph_c=0;
	wire [15:0] DQ; wire [12:0] SA; wire [1:0] SB; wire swe, sras, scas;
	sdram sd(.SDRAM_DQ(DQ),.SDRAM_A(SA),.SDRAM_BA(SB),.SDRAM_nWE(swe),.SDRAM_nRAS(sras),.SDRAM_nCAS(scas),.SDRAM_CLK(cx),
		.SDRAM_DQML(),.SDRAM_DQMH(),.SDRAM_nCS(),.SDRAM_CKE(),.init(init),.clk(clk_vid),.clk_ph(ph_c),.ref_slot(slot),.ref_any(1'b0),
		.idle(idle),.ln_en(1'b1),.ln_stop(1'b0),.quiet(quiet),.ln_req(ln_req),.ln_addr(ln_addr),.ln_ord(ln_ord),.ln_tog(ln_tog),.ln_w0(ln_w0),.ln_w1(ln_w1),
		.ch0_addr(ad),.ch0_rd(crq),.ch0_wr(1'b0),.ch0_din(8'd0),.ch0_dout(q),.ch0_busy());
	// the pins, as in tb/de25/a78_sdram_tb.sv: 3 ns out, 2 ns back
	wire cx_p, oe=sd.dq_oe; wire [2:0] c_p; wire [12:0] A_p; wire [1:0] B_p; wire [15:0] D_p, back; reg oe_p=0;
	assign #3000 cx_p=cx; assign #3000 c_p={sras,scas,swe}; assign #3000 A_p=SA; assign #3000 B_p=SB; always @(oe) oe_p <= #3000 oe;
	assign D_p = oe_p ? sd.dq_out : 16'hzzzz; assign #2000 back=D_p; assign DQ = oe ? 16'hzzzz : back;
	wire [31:0] viol, refs; chip #(.FULL(1)) u1(.sck(cx_p),.cmd(c_p),.A(A_p),.BA(B_p),.DQ(D_p),.viol(viol),.refs(refs));
	integer m, lost_w=0, r0=0; reg [31:0] cs=7; real tr0; reg going=0;
	initial begin #100000; init=0; end
	always @(posedge clk_arm) if (dut.rom_store.rx && !dut.rom_store.drop && dut.rom_store.st != 3'd4) lost_w=lost_w+1;
	always @(posedge clk_vid) if (sd.ln_pend && !sd.ln_act && sd.ln_req_s != ln_req) lost_w=lost_w+1;   // two requests at once
	// one 6507 cycle: 12 clk_sys; the fetch after the write that made the call still goes out, then the address stands
	reg held=0; integer mm;
	always begin
		@(posedge clk_sys); #600; slot=0;
		if (!held && dut.reset_arm==0) begin crq=0; cs=nx(cs); ad={5'd0,cs[30:11]}%(KB*1024); if (!in_call) quiet=0; end
		@(posedge clk_sys); #600; crq=1; repeat (5) @(posedge clk_sys);
		if (going) begin crd=crd+1; if (q !== rom[ad[19:0]]) cbad=cbad+1; end
		#600; held=in_call; @(posedge clk_sys); #600; slot=1; quiet=held; @(posedge clk_sys); #600; slot=0; repeat (3) @(posedge clk_sys);
	end
	always @(posedge clk_sys) if (!in_call) quiet <= #600 mapper_reset;
`endif
	reg [7:0] shadow_ram [0:32767]; integer bad=0, i, c, k, t0, cyc=0, f, len; reg [31:0] s; reg [31:0] pc, tb0, scene; reg [31:0] e;
	always @(posedge clk_arm) cyc=cyc+1;
	task bus(input fetch, input wr, input [31:0] a, input [31:0] d); begin
		#500; mem_req=1; mem_fetch=fetch; mem_write=wr; mem_addr=a; mem_wdata=d; mem_wstrb=wr?4'hF:4'h0; mem_size=fetch?2'd1:2'd2;
		#6000; while (!mem_ready) begin @(posedge clk_arm); #6500; end
		if (mem_abort) bad=bad+1;
		if (!wr) begin
			if (a[31:28]==4) e={shadow_ram[{a[14:2],2'd3}],shadow_ram[{a[14:2],2'd2}],shadow_ram[{a[14:2],2'd1}],shadow_ram[{a[14:2],2'd0}]};
			else e={rom[{a[19:2],2'd3}],rom[{a[19:2],2'd2}],rom[{a[19:2],2'd1}],rom[{a[19:2],2'd0}]};
			if (mem_rdata!==e) begin bad=bad+1; if (bad<5) $display("bad read %h: %h, not %h",a,mem_rdata,e); end
		end else for (i=0;i<4;i=i+1) shadow_ram[{a[14:2],2'd0}+i]=d[i*8+:8];
		@(posedge clk_arm); #500; mem_req=0; mem_write=0;
	end endtask
	// one call: runs of code in a working set of WS KB at `scene`, each with a loop, a table read and RAM work
	// nothing may wait for ever
	integer stuck=0; always @(posedge clk_arm) begin stuck = (mem_req && !mem_ready) || dma_busy ? stuck+1 : 0;
		if (stuck>400000) begin $display("STUCK at %h", mem_addr); $finish; end end
	// LDR: the core leaves the bus alone for a clock after the word
	task ldr(input [31:0] a); begin bus(0,0,a,0); @(posedge clk_arm); end endtask
	reg [31:0] pw;
	task spot; begin s=nx(s); pw=(scene+(s[30:8]%(WS*1024)))%(KB*1024-1024) & ~32'd3; end endtask
	task call; integer r, l, q; reg [2:0] o; begin
		@(posedge clk_sys); #600; in_call=1; repeat (3) @(posedge clk_arm); t0=cyc;
		// KIND 1: straight on, 2 KB of code and a table beside it, neither seen before
		if (KIND==1) begin spot; pc=pw; spot; tb0=pw; for (q=0;q<1024;q=q+1) begin
			bus(1,0,(pc+q*2)%(KB*1024),0); if (q%4==1) ldr((tb0+q)%(KB*1024) & ~32'd3); end end
		// KIND 2: a short loop that follows pointers: a word anywhere, then the word before it, which came last of its line
		if (KIND==2) begin spot; pc=pw; for (q=0;q<300;q=q+1) begin
			for (l=0;l<6;l=l+1) begin bus(1,0,pc+l*2,0); if (l==1) begin spot; ldr(pw); end if (l==3) ldr(pw[4:2]==0?pw+28:pw-4); end end end
		// KIND 3: scattered pieces of code of 1 to 8 instructions, with a jump back in one of four
		if (KIND==3) for (q=0;q<300;q=q+1) begin spot; len=1+s[10:8]; for (l=0;l<len;l=l+1) bus(1,0,pw+l*2,0);
			if (s[12:11]==0 && pw>8) bus(1,0,pw-2,0); end
		// KIND 4: words anywhere, one after another: nothing on the bus but misses
		// now and then code and data that want one place in the store: the code is in it, the data on its way, the code again
		if (KIND==4) for (q=0;q<300;q=q+1) begin spot; pc={pw[31:5],5'd0}^32'h20000;
			if (q%8==0 && KB>128) begin bus(1,0,pc,0); repeat (60) @(posedge clk_arm); bus(1,0,pc^32'h800,0); repeat (60) @(posedge clk_arm); end
			bus(0,0,pw,0);
			if (q%8==0 && KB>128) begin s=nx(s); repeat (10+s[11:8]) @(posedge clk_arm); bus(1,0,pc,0); end end
		// KIND 5: records: three words of one line, any of them in any order, two instructions between them
		if (KIND==5) begin spot; pc=pw; for (q=0;q<250;q=q+1) begin spot; for (l=0;l<3;l=l+1) begin s=nx(s);
			bus(1,0,pc+l*4,0); bus(1,0,pc+l*4+2,0); ldr({pw[31:5],s[30:28],2'b00}); end end end
		// KIND 6: the word of a new line that comes last by the usual order, right after the first, in the shortest loop that does
		// it: LDR, LDR, ADD, BNE and the two fetches a branch throws away. 7: two words at a distance that changes every time
		if (KIND==6 || KIND==7) begin spot; pc=pw; for (q=0;q<300;q=q+1) begin spot; s=nx(s); o=KIND==6 ? 5 : 1+s[30:8]%7;
			bus(1,0,pc,0); ldr(pw); bus(1,0,pc+2,0); ldr({pw[31:5],pw[4:2]+o,2'b00}); for (l=2;l<6;l=l+1) bus(1,0,pc+l*2,0); end end
		// KIND 9: 7 without the fetches and the ARM's own clocks, which no program can do
		if (KIND==9) for (q=0;q<300;q=q+1) begin spot; s=nx(s); o=1+s[30:8]%7; bus(0,0,pw,0); bus(0,0,{pw[31:5],pw[4:2]+o,2'b00},0); end
		if (KIND==0) for (r=0;r<24;r=r+1) begin
			s=nx(s); pc=(scene+(s[30:8]%(WS*1024)))%(KB*1024-1024) & ~32'd1;
			s=nx(s); tb0=(scene+(s[30:8]%(WS*1024)))%(KB*1024-1024) & ~32'd3;
			s=nx(s); len=20+s[29:24];
			for (l=0;l<3;l=l+1) for (q=0;q<len;q=q+1) begin
				bus(1,0,pc+q*2,0);
				if (q%6==3) ldr(tb0+(l*len+q)/6*4);
				if (q%6==5) begin s=nx(s); bus(0,s[20],32'h40000000+{17'd0,s[30:18],2'd0},s); end
			end
		end
		$display("CALL %0d %0d",KIND,cyc-t0); @(posedge clk_sys); #600; in_call=0;
	end endtask
	real tf; task wait_fill; begin
`ifdef MISTER_DE25
		tf=$realtime; wait(dut.rom_store.filled); $display("  store filled %0.2f ms after the DMA", ($realtime-tf)/1e9);
		if ($realtime-tf > 10e9) bad=bad+1;
`endif
		#1000000;
	end endtask
	// digital audio: a byte every 50 us
	integer srd=0; always @(posedge clk_sys) if (sample_done) begin srd=srd+1; if (sample_data !== rom[sample_addr]) bad=bad+1; end
	always begin #50000000; if (go && !sample_busy) begin @(posedge clk_sys); #500; sample_addr=(sample_addr+3)%(KB*1024); sample_request=1; @(posedge clk_sys); #500; sample_request=0; end end
	initial begin
		if(!$value$plusargs("KB=%d",KB)) KB=32; if(!$value$plusargs("LAT=%d",LAT)) LAT=172000; if(!$value$plusargs("CALLS=%d",CALLS)) CALLS=20;
		if(!$value$plusargs("WS=%d",WS)) WS=KB-1; if(!$value$plusargs("SCENE=%d",SCENE)) SCENE=1000; if(!$value$plusargs("STALL=%d",STALL)) STALL=0;
		if(!$value$plusargs("KIND=%d",MIX)) MIX=0;   // 99: the kinds 0 to 7 in turn
		 if(!$value$plusargs("seed=%d",seed)) seed=5; s=seed;
		for (i=0;i<1048576;i=i+1) begin s=nx(s); rom[i]=s[23:16]; end
		for (i=0;i<32768;i=i+1) shadow_ram[i]=0;
`ifdef MISTER_DE25
		for (m=0;m<1048576;m=m+2) begin
			u1.mem[{2'd0, m[13:1], 3'd0, m[19:14]}] = {rom[m+1],rom[m]};                // the console's
			u1.mem[{2'd2, 3'd0, m[19:10], m[9:1]}] = {rom[m+1],rom[m]};  // and the ARM's two copies
			u1.mem[{2'd3, 3'd0, m[19:10], m[9:1]}] = {rom[m+1],rom[m]};
		end
		wait(idle); tr0=$realtime;
`endif
		repeat(10) @(posedge clk_sys); #500; reset_arm=0; repeat(5) @(posedge clk_sys); #500; load_start=1; @(posedge clk_sys); #500; load_start=0;
		load_size=KB*1024; repeat(5) @(posedge clk_sys); #500; load_end=1; @(posedge clk_sys); #500; load_end=0;
		wait(shadow_ready);
		// the mapper's own start: 4 KB of ROM into its RAM, with the console in reset for 20 ms after it (cut to the store's filling)
		repeat(5) @(posedge clk_sys); #500; dma_source=25'h1000; dma_dest=17'd0; dma_count=18'd4096; dma_request=1; @(posedge clk_sys); #500; dma_request=0;
		t0=cyc; @(posedge clk_sys); while (dma_busy) @(posedge clk_sys); $display("CALL 8 %0d",cyc-t0);
		for (i=0;i<4096;i=i+1) shadow_ram[i]=rom[4096+i];
		wait_fill; @(posedge clk_sys); #500; mapper_reset=0; go=1;
`ifdef MISTER_DE25
		repeat (40) @(posedge clk_sys); going=1; u1.chkref=1; r0=refs; tr0=$realtime;
`endif
	 repeat(20) @(posedge clk_arm);
		scene=0; reads=0;
		for (c=0;c<CALLS;c=c+1) begin
			if (c%SCENE==SCENE-1) begin s=nx(s); scene=s[30:8]%(KB*1024); end
			KIND = MIX==99 ? c%8 : MIX; call;
			#20000000; @(posedge clk_arm);
		end
		// the mapper's DMA, ROM to RAM: 1 to 64 bytes from anywhere, then the three copies the mappers begin with; the RAM is read back
		// short copies are DPC+'s alone, out of the first 32 KB: from an image over 128 KB (CALL 10) no mapper makes one
		for (c=0;c<27;c=c+1) begin
			s=nx(s); dma_source=s[30:8]%(KB*1024-64); s=nx(s); dma_dest=s[27:16]; dma_count=1+s[13:8];
			if (c>=24) begin dma_source = c==26 ? 25'h6C00 : 25'd0; dma_dest = c==26 ? 17'hC00 : 17'd0; dma_count = c==24 ? 18'h800 : c==25 ? 18'hC00 : 18'h1400; end
			@(posedge clk_sys); #500; in_call=1; dma_request=1;
			@(posedge clk_sys); #500; dma_request=0; t0=cyc; @(posedge clk_sys); while (dma_busy) @(posedge clk_sys);
			$display("CALL %0d %0d",c<24 && KB>128 ? 10 : 8,cyc-t0); #500; in_call=0;
			for (i=0;i<dma_count;i=i+1) shadow_ram[dma_dest+i]=rom[dma_source+i];
			#5000000; @(posedge clk_arm);
		end
		for (c=0;c<1100;c=c+1) bus(0,0,32'h40000000+c*4,0);
`ifdef MISTER_DE25
		$display("  SDRAM: %0d rule violations, %0d of %0d console reads wrong, %0d words lost, %0d refreshes, %0.0f needed, longest gap %0.1f us",
			viol, cbad, crd, lost_w, refs-r0, ($realtime-tr0)/7812500.0, u1.worst/1e6);
		if (viol!=0 || cbad!=0 || crd<100 || lost_w!=0 || refs-r0 < ($realtime-tr0)/7812500.0-1 || u1.worst > 62500000.0) bad=bad+1000000;
`endif
		if (srd==0) bad=bad+1;
		$display("END bad %0d ddr reads %0d lost %0d samples %0d", bad, reads, lost, srd); $finish;
	end
endmodule
