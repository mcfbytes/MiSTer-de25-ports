// SPDX-License-Identifier: GPL-3.0-or-later
// The core's SDRAM controller (de25/rtl/sdram_a5.sv) against a strict chip model, in lockstep with rtl/sdram.sv on a
// second chip: 2600 and 7800 read schedules, a download at the fastest rate of the host's player and with pauses, code in
// RAM, and 6507 code that hardly ever reads one word twice. With +LN=1 the ARM's lines run beside all of the reads, one behind
// the other or with gaps, and every word that comes is compared. The slots are rtl/top.sv's (tb/de25/a78_console.sh runs those).
`timescale 1ps/1ps
module altddio_out #(parameter extend_oe_disable="",intended_device_family="",invert_output="",lpm_hint="",lpm_type="",
	oe_reg="",power_up_high="",width=1) (input datain_h,datain_l,outclock,output dataout,input aclr,aset,oe,outclocken,sclr,sset);
	assign dataout = 1'b0;
endmodule

module tb;
	real T, P, TCO, TPD;
	reg clk=0; always #(T/2) clk=~clk;
	reg [1:0] div=0; reg clk_sys=0;
	always @(posedge clk) div <= div + 1;
	always @(posedge clk) clk_sys <= (div == 3) ? 1 : (div == 1) ? 0 : clk_sys;   // rises one delta after clk

	reg init=1; reg [24:0] ad=0; reg rd=0, wr=0; reg [7:0] din=0; reg slot=0, dl=0;
	wire [7:0] q, qr; wire busy, busyr, idle;
	integer LN; initial if(!$value$plusargs("LN=%d",LN)) LN=0;
	reg quiet=0, ln_req=0; reg [19:2] ln_addr=0; reg [5:0] ln_ord=6'o21; wire ln_tog; wire [31:0] ln_w0, ln_w1;
	// the DE25 controller and its pins: TCO out, TPD back, SDRAM clock at clk + P + TCO
	reg ph=0; always @(posedge clk) begin #(P) ph=1; end always @(posedge ph) begin #(T/2) ph=0; end
	wire [15:0] DQ; wire [12:0] A; wire [1:0] BA; wire nwe,nras,ncas,cx;
	sdram dut(.SDRAM_DQ(DQ),.SDRAM_A(A),.SDRAM_BA(BA),.SDRAM_nWE(nwe),.SDRAM_nRAS(nras),.SDRAM_nCAS(ncas),.SDRAM_CLK(cx),
		.SDRAM_DQML(),.SDRAM_DQMH(),.SDRAM_nCS(),.SDRAM_CKE(),.init(init),.clk(clk),.clk_ph(ph),.ref_slot(slot),.ref_any(dl),.idle(idle),
		.ln_en(LN!=0),.ln_stop(dl),.quiet(quiet),.ln_req(ln_req),.ln_addr(ln_addr),.ln_ord(ln_ord),.ln_tog(ln_tog),.ln_w0(ln_w0),.ln_w1(ln_w1),
		.ch0_addr(ad),.ch0_rd(rd),.ch0_wr(wr),.ch0_din(din),.ch0_dout(q),.ch0_busy(busy));
	wire cx_p; wire [2:0] c_p; wire [12:0] A_p; wire [1:0] BA_p; wire [15:0] D_p, D_c;
	assign #(TCO) cx_p=cx; assign #(TCO) c_p={nras,ncas,nwe}; assign #(TCO) A_p=A; assign #(TCO) BA_p=BA;
	wire oe = dut.dq_oe; reg oe_p=0; always @(oe) oe_p <= #(TCO) oe;
	wire [15:0] dq_out_p; assign #(TCO) dq_out_p = dut.dq_out;
	assign D_p = oe_p ? dq_out_p : 16'hzzzz;
	wire [31:0] viol, refs; chip #(.FULL(1)) u1(.sck(cx_p),.cmd(c_p),.A(A_p),.BA(BA_p),.DQ(D_p),.viol(viol),.refs(refs));
	wire [15:0] back; assign #(TPD) back = D_p;
	assign DQ = oe ? 16'hzzzz : back;

	// rtl/sdram.sv on its own chip, at a phase that works for it with no pad delay
	reg phr=0; always @(posedge clk) begin #(T-1000) phr=1; end always @(posedge phr) begin #(T/2) phr=0; end
	wire [15:0] DQr; wire [12:0] Ar; wire [1:0] BAr; wire nwer,nrasr,ncasr;
	sdram_ref rf(.SDRAM_DQ(DQr),.SDRAM_A(Ar),.SDRAM_BA(BAr),.SDRAM_nWE(nwer),.SDRAM_nRAS(nrasr),.SDRAM_nCAS(ncasr),.SDRAM_CLK(),
		.SDRAM_DQML(),.SDRAM_DQMH(),.SDRAM_nCS(),.SDRAM_CKE(),.init(init),.clk(clk),
		.ch0_addr(ad),.ch0_rd(rd),.ch0_wr(wr),.ch0_din(din),.ch0_dout(qr),.ch0_busy(busyr));
	wire [31:0] violr, refsr; chip u2(.sck(phr),.cmd({nrasr,ncasr,nwer}),.A(Ar),.BA(BAr),.DQ(DQr),.viol(violr),.refs(refsr));

	reg [7:0] exp [0:4095]; integer k, bad=0, diff=0, reads=0, lateb=0, n; reg [31:0] s=1; reg cmp=0; reg last_slot_req=0;
	function [24:0] addr(input [11:0] i); addr = {1'b0, i[11], 4'd0, i[10:4], 8'd0, i[3:0]}; endfunction   // banks 0 and 1: the ARM's copies are in 2 and 3
	task rnd; s = s*1103515245 + 12345; endtask
	always @(negedge clk) if (cmp) begin
		if (q !== qr) diff = diff + 1;
		if (rd && busyr && !busy) lateb = lateb + 1;
	end
	// the ARM's side of the lines, on its clock: a second line is asked for once a word of the first is here
	reg ca=0; always #(T*0.4) ca=~ca;
	reg t1=0, seen=0, odd=0, lnrun=0; reg [2:0] rn=0; reg [31:0] ls=77, got; reg [11:0] li [0:1]; reg [5:0] lo [0:1]; integer owed=0, gap=0, lines=0, lbad=0, k2;
	wire [2:0] off; a78_line_order lord(.n(rn),.ord(lo[0]),.off(off)); reg [2:0] wn;
	always @(posedge ca) begin
		t1<=ln_tog; seen<=t1; if (gap>0) gap=gap-1;
		if (t1!=seen) begin
			got = odd ? ln_w1 : ln_w0; odd=~odd; wn=li[0][3:2]+off;   // the first 16 bytes of a line are known
			if (owed==0) lbad=lbad+1;
			if (!wn[2] && got!=={exp[{li[0][11:4],wn[1:0],2'd3}],exp[{li[0][11:4],wn[1:0],2'd2}],exp[{li[0][11:4],wn[1:0],2'd1}],exp[{li[0][11:4],wn[1:0],2'd0}]}) lbad=lbad+1;
			owed=owed-1; rn=rn+1; if (rn==0) begin lines=lines+1; li[0]=li[1]; lo[0]=lo[1]; end
		end
		if (lnrun && gap==0 && (owed==0 || (owed<8 && t1==ln_tog))) begin
			ls=ls*1664525+1013904223; k2=owed!=0; li[k2]={2'd0,ls[27:18]}; lo[k2]=ls[10:8]==0 || ls[13:11]==0 || ls[10:8]==ls[13:11] ? 6'o21 : ls[13:8];
			ln_addr<=addr(li[k2])>>2; ln_ord<=lo[k2]; ln_req<=~ln_req; owed=owed+8; gap = ls[31:30]==0 ? ls[29:24] : 0; end
	end
	// one 7800 MARIA cycle: 2 clk_sys, the request on the mclk1 tick; the CPU or MARIA reads q before the next tick
	reg [11:0] cur; reg flag;
	task maria(input integer pct); begin
		rnd; flag = (s[30:24] % 100) < pct; if (flag) begin rnd; if (s[20]) cur = s[27:16]; else cur = cur ^ 1; end
		@(posedge clk_sys); #200; if (flag) ad = addr(cur); rd = flag; slot = !flag;
		@(posedge clk_sys); #200; rd = 0; slot = 0; #(T*3 + T/2);
		if (flag) begin reads=reads+1; if (q !== exp[cur]) bad=bad+1; end
	end endtask
	// one 6507 cycle at a cartridge address (wr26 = 0) or elsewhere, with the slot one clk_sys after phase 2; HALF is the
	// clk_sys from phase 1 to phase 2: 6 on the TIA's clock, 4 on MARIA's
	integer HALF=6; real gapmax=0;
	task cyc26(input [11:0] c, input hold, input check); begin quiet = hold && LN!=0;
		@(posedge clk_sys); #200; slot=0; if (!hold) begin rd=0; cur=c; ad=addr(c); end
		@(posedge clk_sys); #200; rd=1; repeat (HALF-1) @(posedge clk_sys);
		if (check) begin reads=reads+1; if (q !== exp[cur]) bad=bad+1; end
		@(posedge clk_sys); #200; slot=1; @(posedge clk_sys); #200; slot=0; repeat (HALF-3) @(posedge clk_sys);
	end endtask
	// refreshes and the longest gap of one stretch, against one each 7.8125 us and 62.5 us
	real t0; integer c0, c1, short=0;
	task mark; begin c0=refs; c1=refsr; t0=$realtime; u1.worst=0; end endtask
	task judge(input [8*40:1] what); real need; begin need=($realtime-t0)/7812500.0;
		$display("  %0s: %0d refreshes, %0.0f needed, upstream %0d, longest gap %0.1f us", what, refs-c0, need, refsr-c1, u1.worst/1e6);
		if (refs-c0 < need-1 || u1.worst > 62500000.0) short=short+1; if (u1.worst > gapmax) gapmax=u1.worst; end endtask
	// one 6507 cycle: 12 clk_sys, the request level low for one of them when the address changes
	task cpu26; begin
		rnd; @(posedge clk_sys); #200; if (s[22:21] != 0) begin rnd; cur = s[23] ? s[27:16] : cur ^ 1; rd = 0; end ad = addr(cur);
		@(posedge clk_sys); #200; rd = 1; repeat (3) @(posedge clk_sys);
		reads=reads+1; if (q !== exp[cur]) bad=bad+1;
		repeat (2) @(posedge clk_sys); #200; slot = 1; @(posedge clk_sys); #200; slot = 0; repeat (4) @(posedge clk_sys);
	end endtask
	integer ram, upr, DIV; initial if(!$value$plusargs("DIV=%d",DIV)) DIV=1;
	initial begin
		if(!$value$plusargs("T=%f",T)) T=17460; if(!$value$plusargs("P=%f",P)) P=13000;
		if(!$value$plusargs("TCO=%f",TCO)) TCO=3000; if(!$value$plusargs("TPD=%f",TPD)) TPD=2000;
		cur=0; repeat(20) @(posedge clk); init=0;
		#215000000;
		if (!idle) begin $display("FAIL: not started after 215 us"); bad=bad+1000; end
		// the download: a byte each 5 clk_sys, the shortest gap the host's player makes, whatever the wait says
		dl=1; for (k=0;k<4096;k=k+1) begin rnd; exp[k]=s[23:16]; @(posedge clk_sys); #200; ad=addr(k); din=exp[k]; wr=1;
			@(posedge clk_sys); #200; wr=0; repeat(3) @(posedge clk_sys); end
		// a pause of 1 ms in which only the controller can refresh; then a byte at every step against a refresh
		repeat(8) @(posedge clk_sys); mark; u1.chkref=1; #1000000000; judge("download stopped for 1 ms"); u1.chkref=0;
		for (k=0;k<1600;k=k+1) begin rnd; exp[k]=s[23:16]; @(posedge clk_sys); #200; ad=addr(k); din=exp[k]; wr=1;
			@(posedge clk_sys); #200; wr=0; repeat(3 + (k%23)) @(posedge clk_sys); end
		repeat(8) @(posedge clk_sys); dl=0; repeat(8) @(posedge clk_sys);
		// every byte back, from both controllers (rtl/sdram.sv's own start-up is not checked by the chip here)
		cmp=1; u1.chkref=1; mark; lnrun=LN!=0;
		for (k=0;k<4096;k=k+1) begin @(posedge clk_sys); #200; ad=addr(k); rd=1; @(posedge clk_sys); #200; rd=0;
			#(T*3+T/2); if (q!==exp[k]) bad=bad+1; reads=reads+1; end
		for (k=0;k<20000/DIV;k=k+1) maria(70);
		for (k=0;k<4000/DIV;k=k+1) cpu26;
		rd=0; @(posedge clk_sys); judge("7800 and 2600 reads at random"); mark;
		// a program in RAM: hardly any cartridge read for 3 ms
		for (k=0;k<20000/DIV;k=k+1) maria(1);
		ram=refs-c0; upr=refsr-c1; judge("7800 program in RAM");
		if (DIV == 1) for (n=0;n<2;n=n+1) begin rd=1; HALF = n ? 4 : 6;
			// STA WSYNC; DEX; BNE at an odd address: 8 cycles, then held to the end of the line
			mark; for (k=0;k<47;k=k+1) begin
				cyc26(12'h101,0,1); cyc26(12'h102,0,1); cyc26(12'h002,0,0); cyc26(12'h103,0,1); repeat (68) cyc26(0,1,0);
				cyc26(12'h104,0,1); cyc26(12'h104,1,1); cyc26(12'h105,0,1); cyc26(12'h106,0,1); end
			judge(n ? "2600, a WSYNC loop, MARIA's clock" : "2600, a WSYNC loop");
			// LDA zp; STA zp, straight on, at odd addresses: no word is read twice running
			mark; for (k=0;k<1000;k=k+1) begin cyc26(12'h201+{k,1'b0},0,1); cyc26(12'h202+{k,1'b0},0,1); cyc26(12'h080,0,0); end
			judge(n ? "2600, zero-page code, MARIA's clock" : "2600, zero-page code");
			mark; cyc26(12'h333,0,1); repeat (3600) cyc26(0,1,1); judge(n ? "2600, held 3 ms, MARIA's clock" : "2600, held 3 ms by the ARM");
		end
		lnrun=0; rd=0; quiet=0; #2000000;
		$display("  %0d lines for the ARM, %0d words wrong", lines, lbad); if (LN!=0 && (lines<1000 || owed!=0)) lbad=lbad+1;
		$display("T=%0.0f P=%0.0f rt=%0.0f: bad %0d/%0d, lockstep %0d, viol %0d, refreshes %0d (RAM code %0d, upstream %0d), longest gap %0.1f us, stretches short of refresh %0d",
			T,P,TCO+TPD,bad,reads,diff,viol,refs,ram,upr,gapmax/1e6,short);
		if (lbad==0 && bad==0 && diff==0 && viol==0 && short==0) $display("OK"); else $display("BAD");
		$finish;
	end
endmodule
