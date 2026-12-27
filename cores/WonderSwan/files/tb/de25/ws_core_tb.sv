// SPDX-License-Identifier: GPL-3.0-or-later
// Two whole consoles (GHDL's netlist of SwanTop) on one program and the same pads. One is on rtl/sdram.sv as the
// DE25-Nano builds it and the strict chip; the other on a perfect memory that answers when the DE10's controller does,
// 9 clk_ram after the request. Every output must be equal on every clk_sys: normal speed, fast forward, CPU turbo, a
// pause, a savestate made and loaded. Run by ws_core.sh (+rom=FILE of 16-bit words, +words=N, +ms=N, +hold=N ms a key,
// +prog=N a progress line every N ms, +lat=N, +ram=N the header's RAM type, 1 to 5: savestates then move the cartridge RAM).
`timescale 1ps/1ps

module console(input clk, clk_ram, reset, pause, ff, turbo, save, load, input [10:0] key, input [23:0] mask,
	input [15:0] kind, input rtc, color, input [12:0] ba, input [15:0] bd, input bw, output ref_o, rd, wr, output [1:0] be, output [24:0] addr,
	output [15:0] dw, input [15:0] dr, output [106:0] seen, output we, output loaded);
wire [14:0] pa; wire [11:0] pd; wire [15:0] al, ar; wire vert, ew;
wire [63:0] sdi; reg [63:0] sdo=0; wire [25:0] sa; wire srnw, sena; wire [7:0] sbe; reg sack=0;
reg [63:0] ssm[0:(1<<19)-1];                 // the savestate slot's memory
assign seen = {ref_o, rd, wr, be, addr, dw, pa, pd, we, vert, al, ar} ^ 107'd0;
always @(posedge clk) begin
	sack <= sena;
	if(sena) begin
		if(srnw) sdo <= ssm[sa[19:1]];
		else for(int i=0;i<8;i=i+1) if(sbe[i]) ssm[sa[19:1]][i*8 +: 8] <= sdi[i*8 +: 8];
	end
end
SwanTop u(.clk(clk), .clk_ram(clk_ram), .reset_in(reset), .pause_in(pause), .EXTRAM_doRefresh(ref_o), .EXTRAM_read(rd),
	.EXTRAM_write(wr), .EXTRAM_be(be), .EXTRAM_addr(addr), .EXTRAM_datawrite(dw), .EXTRAM_dataread(dr), .eepromWrite(ew),
	.eeprom_addr(10'd0), .eeprom_din(16'd0), .eeprom_dout(), .eeprom_req(1'b0), .eeprom_rnw(1'b1), .maskAddr(mask),
	.romtype(kind[7:0]), .ramtype(kind[15:8]), .hasRTC(rtc), .bios_wraddr(ba), .bios_wrdata(bd), .bios_wr(bw),
	.bios_wrcolor(bw), .vertical(vert), .pixel_out_addr(pa), .pixel_out_data(pd), .pixel_out_we(we), .audio_l(al),
	.audio_r(ar), .isColor(color), .fastforward(ff), .turbo(turbo), .KeyY1(key[0]), .KeyY2(key[1]), .KeyY3(key[2]),
	.KeyY4(key[3]), .KeyX1(key[4]), .KeyX2(key[5]), .KeyX3(key[6]), .KeyX4(key[7]), .KeyStart(key[8]), .KeyA(key[9]),
	.KeyB(key[10]), .link_enabled(1'b0), .serial_rx(1'b1), .serial_tx(), .RTC_timestampNew(1'b0),
	.RTC_timestampIn(32'd0), .RTC_timestampSaved(32'd0), .RTC_savedtimeIn(42'd0), .RTC_saveLoaded(1'b0),
	.RTC_timestampOut(), .RTC_savedtimeOut(), .increaseSSHeaderCount(1'b1), .save_state(save), .load_state(load),
	.savestate_number(2'd0), .state_loaded(loaded), .SAVE_out_Din(sdi), .SAVE_out_Dout(sdo), .SAVE_out_Adr(sa),
	.SAVE_out_rnw(srnw), .SAVE_out_ena(sena), .SAVE_out_be(sbe), .SAVE_out_done(sack), .rewind_on(1'b0),
	.rewind_active(1'b0));
endmodule

module ws_core_tb;
reg clk_ram=0, clk_sys=0, clk_ph=0; integer c=0;
always #4521 begin
	clk_ram = ~clk_ram;
	if(clk_ram) begin c=(c==2)?0:c+1; if(c==0) clk_sys=1; end
	else if(c==1) clk_sys=0;
end
always @(clk_ram) clk_ph <= #4521 clk_ram;

reg         reset=1, init=1, pause=0, ff=0, turbo=0, save=0, load=0;
reg  [10:0] key=0;
reg  [15:0] rom[0:(1<<23)-1];
integer     words=0, ms=100, lat=9, hold=20, prog_ms=0, ram=0, i, w;
reg  [15:0] kind; reg rtc, color; reg [23:0] mask;
reg  [12:0] ba=0; reg [15:0] bd=0; reg bw=0;
string      f;

wire refa, rda, wra, refb, rdb, wrb, wea, web, la, lb;
wire [1:0] bea, beb; wire [24:0] aa, ab; wire [15:0] da, db, qa; reg [15:0] qb=0;
wire [106:0] sa, sb;
console a(clk_sys, clk_ram, reset, pause, ff, turbo, save, load, key, mask, kind, rtc, color, ba, bd, bw, refa, rda, wra, bea, aa, da, qa, sa, wea, la);
console b(clk_sys, clk_ram, reset, pause, ff, turbo, save, load, key, mask, kind, rtc, color, ba, bd, bw, refb, rdb, wrb, beb, ab, db, qb, sb, web, lb);

wire [15:0] dq; wire [12:0] A; wire [1:0] BA; wire ml, mh, ncs, nwe, nras, ncas, cke, sclk;
sdram u(.init(init), .clk(clk_ram), .clk_ph(clk_ph), .doRefresh(refa), .SDRAM_DQ(dq), .SDRAM_A(A), .SDRAM_DQML(ml),
	.SDRAM_DQMH(mh), .SDRAM_BA(BA), .SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas),
	.SDRAM_CKE(cke), .SDRAM_CLK(sclk), .ch1_addr(26'd0), .ch1_dout(), .ch1_din(16'd0), .ch1_req(1'b0), .ch1_rnw(1'b1),
	.ch1_ready(), .ch2_addr(26'd0), .ch2_dout(), .ch2_din(16'd0), .ch2_req(1'b0), .ch2_rnw(1'b1), .ch2_ready(),
	.ch3_addr({2'b00,aa[24:1]}), .ch3_dout(qa), .ch3_din(da), .ch3_be(bea), .ch3_req(rda|wra), .ch3_rnw(rda), .ch3_ready());
chip           c0(sclk,  ncs, nras, ncas, nwe, A, BA, dq);
chip #(.AB(4)) c1(sclk, ~ncs, nras, ncas, nwe, A, BA, dq);

// the perfect memory: a request is taken on its first clk_ram, the word is there lat clocks later
reg [15:0] m[0:(1<<24)-1];
reg        r1=0; reg [15:0] pipe[0:31]; reg [31:0] pv=0;
always @(posedge clk_ram) begin
	r1 <= rdb|wrb; pv <= pv<<1;
	for(i=31;i>0;i=i-1) pipe[i] <= pipe[i-1];
	if((rdb|wrb) & ~r1) begin
		if(rdb) begin pipe[0] <= m[ab[24:1]]; pv[0] <= 1; end
		else begin if(beb[0]) m[ab[24:1]][7:0] <= db[7:0]; if(beb[1]) m[ab[24:1]][15:8] <= db[15:8]; end
	end
	if(pv[lat-2]) qb <= pipe[lat-2];
end

integer n=0, bad=0, pixels=0, reads=0, writes=0, ffreads=0, loads=0;
reg rd1=0, wr1=0;
always @(posedge clk_sys) if(!reset) begin
	if(prog_ms!=0 && n%(36864*prog_ms)==0) $display("- %0d ms: %0d pixels, %0d reads, %0d writes, %0d differ", n/36864, pixels, reads, writes, bad);
	n <= n+1; rd1 <= rda; wr1 <= wra;
	if(sa!==sb) begin
		if(bad<10) $display("clk_sys %0d: the consoles differ, %h and %h (ff %0d turbo %0d pause %0d)", n, sa, sb, ff, turbo, pause);
		bad <= bad+1;
	end
	if(wea) pixels <= pixels+1;
	if(rda&~rd1) begin reads <= reads+1; if(ff) ffreads <= ffreads+1; end
	if(wra&~wr1) writes <= writes+1;
	if(la) loads <= loads+1;
end

// a stand-in for the boot ROM, which cannot be in the repository: it copies "mov al,1; out A0h,al; jmp FFFF:0000" to
// 0000:0400 and jumps there, so the console's ROM is off and the cartridge starts
task boot(input [12:0] at, input [15:0] w); begin ba=at; bd=w; bw=1; @(posedge clk_sys); #1 bw=0; end endtask
reg [15:0] prog[0:18] = '{16'h31FC,16'h8EC0,16'hBCD0,16'h2000,16'hC08E,16'h00BF,16'hB804,16'h01B0,16'hB8AB,16'hA0E6,
	16'hB8AB,16'h00EA,16'hB8AB,16'hFF00,16'hB8AB,16'h00FF,16'hEAAB,16'h0400,16'h0000};

task wait_ms(input integer t); repeat(t*36864) @(posedge clk_sys); #1; endtask
initial begin
	if(!$value$plusargs("rom=%s",f) || !$value$plusargs("words=%d",words)) $fatal(1,"no +rom or +words");
	if($value$plusargs("ms=%d",ms)) ; if($value$plusargs("lat=%d",lat)) ; if($value$plusargs("hold=%d",hold)) ; if($value$plusargs("prog=%d",prog_ms)) ;
	if($value$plusargs("ram=%d",ram)) ;
	$readmemh(f, rom, 0, words-1);
	// as the download leaves it: the file at 0, its last words the cartridge's header (WonderSwan.sv: lastdata)
	for(i=0;i<words;i=i+1) begin c0.mem[i]=rom[i]; m[i]=rom[i]; end
	kind=rom[words-3]; rtc=rom[words-2][8]; color=rom[words-5][8]; mask=words*2-1;
	if(ram!=0) begin
		kind[15:8]=ram;
		for(i=0;i<(1<<18);i=i+1) begin c0.mem[24'h800000+i]=$random; m[24'h800000+i]=c0.mem[24'h800000+i]; end
	end
	repeat(20) @(posedge clk_ram); #1 init=0;
	repeat(24000) @(posedge clk_ram);
	@(posedge clk_sys); #1;
	for(w=0;w<19;w=w+1) boot(13'h1000+2*w, prog[w]);   // not i: the perfect memory's pipe counts with it
	boot(13'h1FF0,16'h00EA); boot(13'h1FF2,16'h0000); boot(13'h1FF4,16'h00FF);   // jmp FF00:0000
	reset=0;
	wait_ms(ms);
	for(int k=0;k<11;k=k+1) begin key=11'd1<<k; wait_ms(hold); key=0; wait_ms(hold); end
	save=1; @(posedge clk_sys); #1 save=0; wait_ms(40);
	ff=1; wait_ms(ms); pause=1; wait_ms(1); pause=0; wait_ms(ms/4);
	turbo=1; wait_ms(ms/4); ff=0; wait_ms(ms/4); turbo=0;
	load=1; @(posedge clk_sys); #1 load=0; wait_ms(60);
	ff=1; wait_ms(ms/4); ff=0;
	if(ram!=0) begin save=1; @(posedge clk_sys); #1 save=0; wait_ms(40); end        // reads back what the load wrote
	repeat(60) begin @(posedge clk_sys); #1 pause=$random; end
	pause=0; wait_ms(5);
	$display("%0d clk_sys, %0d pixels, %0d reads (%0d in fast forward), %0d writes, %0d states loaded; clocks that differ %0d",
		n, pixels, reads, ffreads, writes, loads, bad);
	c0.rep("chip 0"); c1.rep("chip 1");
	if(bad==0 && c0.viol(0)==0 && c1.viol(0)==0 && pixels>300000 && reads>100000 && ffreads>10000 && loads>0 && (ram==0 || writes>16000))
		$display("PASS ws_core"); else $display("FAIL ws_core");
	$finish;
end
endmodule
