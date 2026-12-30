// SPDX-License-Identifier: GPL-3.0-or-later
// This board's emu beside upstream's (up_emu), each with its own hps_io, loaded and driven over HPS_BUS the way Main does it.
// The picture, sync, sound, the 6809's bus, the DDR writes and HPS_BUS are compared before every falling edge of clk_48.
//   +mod=N +frames=N +st=HEX the options (status) +pad +ref (no compare; must still show a picture)
`timescale 1ns/1ps
module robotron_emu_tb;
reg c50 = 0; always #10 c50 = ~c50;
reg rst = 1, osd = 0;
reg [15:0] din = 0; reg stb = 0, ion = 0, fpn = 0;
wire [383:0] bus0, bus1;
`define HB(b) assign b[31:16] = din, b[33] = stb, b[34] = ion, b[35] = fpn, b[45:38] = 0, b[94:46] = 0;
`HB(bus0)
`HB(bus1)
`define EMU(m, i, n) \
	wire [7:0] r``n, g``n, b``n, bc``n, be``n; wire hs``n, vs``n, de``n, ce``n, we``n, rd``n, fben``n; wire [15:0] l``n, a``n; wire [28:0] ad``n; wire [63:0] dd``n; \
	m i(.CLK_50M(c50), .RESET(rst), .HPS_BUS(bus``n), .OSD_STATUS(osd), .VGA_R(r``n), .VGA_G(g``n), .VGA_B(b``n), .VGA_HS(hs``n), .VGA_VS(vs``n), \
		.VGA_DE(de``n), .CE_PIXEL(ce``n), .AUDIO_L(l``n), .AUDIO_R(a``n), .FB_EN(fben``n), .FB_VBL(1'b0), .FB_LL(1'b0), .DDRAM_BUSY(1'b0), \
		.DDRAM_BURSTCNT(bc``n), .DDRAM_ADDR(ad``n), .DDRAM_DIN(dd``n), .DDRAM_BE(be``n), .DDRAM_WE(we``n), .DDRAM_RD(rd``n), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0));
`EMU(emu, dut, 0)
`EMU(up_emu, up, 1)

wire clk = dut.clk_vid;
integer blit = 0, spch = 0, cmosw = 0;
reg [15:0] sd = 0; reg hd = 1;
integer bad = 0, frames = 0, lit = 0, wrs = 0, snd = 0, cmp = 0, diff = 0, upreq = 0, skew = 0;
reg vd = 0; reg [15:0] ld = 0; bit on = 0, ref_ = 0, reqd = 0;
always @(negedge clk) begin
	sd <= dut.speech; hd <= dut.soc.cpu_halt_n;
	if (on && dut.speech !== sd) spch <= spch + 1;
	if (hd & ~dut.soc.cpu_halt_n & ~dut.pause_cpu) blit <= blit + 1;
	vd <= vs0; ld <= a0; reqd <= dut.ioctl_upload_req;
	if (vd & ~vs0) begin frames <= frames + 1; $display("     frame %0d at %0t ns, %0d lit", frames, $time, lit); $fflush; end
	if (ce0 & de0 && {r0, g0, b0} != 0) lit <= lit + 1;
	if (we0) wrs <= wrs + 1;
	if (a0 != ld) snd <= snd + 1;
	if (dut.ioctl_upload_req & ~reqd) upreq <= upreq + 1;
	if (dut.clk_sys !== up.clk_sys || dut.clk_vid !== up.clk_vid) skew <= skew + 1;
	if (on && !ref_) begin
		cmp <= cmp + 1;
		if ({r0, g0, b0, hs0, vs0, de0, ce0, a0, l0, we0, fben0, we0 ? {ad0, dd0, be0} : 101'd0, bus0[37:36], bus0[32], bus0[15:0], dut.soc.cpu_a, dut.soc.cpu_dout, dut.soc.cpu_rwn, dut.soc.snd_addr, dut.soc.select_sound, dut.ioctl_din}
		 !== {r1, g1, b1, hs1, vs1, de1, ce1, a1, l1, we1, fben1, we1 ? {ad1, dd1, be1} : 101'd0, bus1[37:36], bus1[32], bus1[15:0], up.soc.cpu_a, up.soc.cpu_dout, up.soc.cpu_rwn, up.soc.snd_addr, up.soc.select_sound, up.ioctl_din}) begin
			if (diff == 0) $display("     first difference at %0t, frame %0d: picture %h/%h sound %h/%h cpu %h %h/%h %h ddr %b/%b q %h/%h din %h/%h", $time, frames,
				{r0, g0, b0}, {r1, g1, b1}, a0, a1, dut.soc.cpu_a, dut.soc.cpu_dout, up.soc.cpu_a, up.soc.cpu_dout, we0, we1,
				bus0[15:0], bus1[15:0], dut.ioctl_din, up.ioctl_din);
			diff <= diff + 1;
			if (diff > 2000) verdict;
		end
	end
end

task ck(input string what, input bit ok); begin $display("%s %s", ok ? "ok  " : "FAIL", what); if (!ok) bad++; end endtask
task tick(input integer n); repeat (n) @(negedge dut.clk_sys); endtask
task w(input [15:0] v); begin din = v; stb = 1; tick(1); stb = 0; tick(3); end endtask
task uio(input [15:0] op, input [15:0] v, input [15:0] v2); begin ion = 1; tick(2); w(op); w(v); w(v2); ion = 0; tick(3); end endtask
task fio(input [15:0] op, input [15:0] v); begin fpn = 1; tick(2); w(op); w(v); fpn = 0; tick(3); end endtask
task send(input [7:0] index, input string f, input integer len, input integer v);
	integer fd;
	begin
		fd = (f == "") ? 0 : $fopen(f, "rb");
		if (f != "" && fd == 0) begin $display("FAIL no %s", f); $finish; end
		fio(16'h55, index); fio(16'h53, 16'hFF);
		fpn = 1; tick(2); w(16'h54);
		for (int i = 0; i < len; i++) w((f == "") ? 16'(v) : 16'($fgetc(fd)));
		fpn = 0; tick(3); fio(16'h53, 0); tick(20);
		if (f != "") $fclose(fd);
	end
endtask
reg [7:0] got [0:1023], nv [0:1023];
task upload;                 // index 4 back to the host, as Main reads it
	begin
		fio(16'h55, 4); fio(16'h53, 16'hAA); tick(200);
		fpn = 1; tick(2); w(16'h54);
		for (int i = 0; i < 1024; i++) begin w(0); tick(4); got[i] = bus0[7:0]; end
		fpn = 0; tick(3); fio(16'h53, 0);
	end
endtask
integer modv = 0, nf = 6, n, fd; reg [31:0] st = 0;
task verdict; begin
	ck($sformatf("same as upstream on %0d clocks, %0d differ", cmp, diff), ref_ || (diff == 0 && cmp > 100000));
	ck($sformatf("the two sides' clocks agree, %0d off", skew), skew == 0);
	$display("%s: robotron_emu mod %0d st %h", bad == 0 ? "PASS" : "FAIL", modv, st); $finish;
end endtask
initial begin
	if ($value$plusargs("mod=%d", modv)) ; if ($value$plusargs("frames=%d", nf)) ; if ($value$plusargs("st=%h", st)) ; ref_ = $test$plusargs("ref");
	tick(100);
	uio(16'h1E, st[15:0], st[31:16]);
	send(1, "", 1, modv); ck("index 1 sets the game", dut.mod == modv);
	if (modv == 8 || modv == 9) send(0, "blaster.bin", 327680, 0); else send(0, "rom.bin", 75776, 0);
	send(254, "", 1, 8'h00);
	send(4, "nv.bin", 1024, 0);
	tick(200); on = 1;
	rst = 0;
	n = frames; while (frames < n + 3) tick(1000);
	uio(16'h02, 16'h0391, 0);                             // some buttons and directions
	n = frames; while (frames < n + nf) tick(1000);
	// the OSD opens: pause, the scores are read out of the CMOS RAM and compared, then the file is written again while paused
	osd = 1; tick(40000);
	upload;
	fd = $fopen("nv.bin", "rb"); n = $fread(nv, fd); $fclose(fd);
	n = 0; for (int i = 0; i < 1024; i++) n += got[i] !== nv[i];
	ck($sformatf("the score file came back through the CMOS RAM (the program writes cell 32): %0d bytes differ", n), n <= 1);
	send(4, "nv2.bin", 1024, 0); tick(2000);
	osd = 0; n = frames; while (frames < n + 2) tick(1000);
	osd = 1; tick(40000); upload;
	fd = $fopen("nv2.bin", "rb"); n = $fread(nv, fd); $fclose(fd);
	n = 0; for (int i = 0; i < 1024; i++) n += got[i] !== nv[i];
	ck($sformatf("a second score file, written while paused, comes back: %0d bytes differ", n), n <= 1);
	osd = 0; n = frames; while (frames < n + 1) tick(1000);
	ck($sformatf("picture %0d lit dots, sound %0d changes, %0d DDR writes, %0d upload requests", lit, snd, wrs, upreq),
		lit > 10000 && snd > 100 && (st[2] || (modv != 6 && modv != 7) || wrs > 10000));
	ck($sformatf("the blitter halted the CPU %0d times, speech %0d changes", blit, spch), blit > 100 && spch > 20);
	verdict;
end
endmodule
