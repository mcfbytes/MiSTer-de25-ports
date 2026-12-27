// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/fm7_lock.sh: the FM-7 as the DE25 build has it against upstream's text, one clock, one stimulus. At every rising edge
// of CLKSYS both must show the same buses, picture, sound, tape and disk requests; it ends at the first LIMIT differences.
// plusargs: MS (length), MACHINE (0 FM-7, 1 FM77AV, 2 FM-8), NORMAL (tape speed), DISK=file (.d77, not in the repository),
// OWN (the programs of fm7_lock_rom.py: keys all the time, and a run must have used every device)
`define SIDE side_a
`define M(x) x
`include "fm7_lock_side.svh"
`undef SIDE
`undef M
`define SIDE side_b
`define M(x) up_``x
`include "fm7_lock_side.svh"

module fm7_lock_tb(input wire clk);

localparam integer LIMIT = 20;
integer ms = 300, machine = 0, normal = 0, own = 0, disk_n = 0, fd, bad = 0;
reg [8*256-1:0] name;
reg [7:0] disk [0:(1<<21)-1];
initial begin
	void'($value$plusargs("MS=%d", ms));
	void'($value$plusargs("MACHINE=%d", machine));
	void'($value$plusargs("NORMAL=%d", normal));
	void'($value$plusargs("OWN=%d", own));
	if ($value$plusargs("DISK=%s", name)) begin
		fd = $fopen(name, "rb");
		if (fd == 0) $fatal(1, "no disk image");
		disk_n = $fread(disk, fd);
		$fclose(fd);
	end
end

`define WIRES(P) \
	wire [31:0] P``_lba, P``_pos; wire [1:0] P``_sd_rd, P``_sd_wr; wire [7:0] P``_din; wire [2:0] P``_grb; wire [23:0] P``_rgb; \
	wire [9:0] P``_psg; wire signed [15:0] P``_fm; wire [24:0] P``_ta; \
	wire P``_hb, P``_vb, P``_hs, P``_vs, P``_ce, P``_caps, P``_buz, P``_mot, P``_tur, P``_cin, P``_play, P``_trd;
`WIRES(a)
`WIRES(b)

reg [63:0] t = 64'd0;
always @(posedge clk) t <= t + 64'd1;
wire resetn = (t < 8) | (t > 5000);

// keys: P 1 return, then RUN"" return (the tape), one event each 40 ms from 2.2 s (FM77AV: 4 s)
localparam integer NK = 24;
reg [9:0] keys [0:NK-1];
integer k;
initial begin
	for (k = 0; k < NK; k = k + 1) keys[k] = 10'd0;
	keys[0] = 10'h24D; keys[1] = 10'h04D; keys[2] = 10'h216; keys[3] = 10'h016; keys[4] = 10'h25A; keys[5] = 10'h05A;
	keys[6] = 10'h22D; keys[7] = 10'h02D; keys[8] = 10'h23C; keys[9] = 10'h03C; keys[10] = 10'h231; keys[11] = 10'h031;
	keys[12] = 10'h212; keys[13] = 10'h21E; keys[14] = 10'h01E; keys[15] = 10'h21E; keys[16] = 10'h01E; keys[17] = 10'h012;
	keys[18] = 10'h25A; keys[19] = 10'h05A;
end
reg [10:0] ps2 = 11'd0;
integer    ki = 0;
wire [63:0] key_at = 64'd48000 * ((machine == 1 ? 64'd4000 : 64'd2200) + 64'd40 * ki);
// OWN: another key goes down and up each 2.7 ms, now and then with shift, control, Caps Lock or BREAK
reg [31:0] kr = 32'h2545F491;
reg  [8:0] kc = 9'd0;
wire [8:0] kmod = kr[6:5] == 2'd0 ? 9'h012 : kr[6:5] == 2'd1 ? 9'h014 : kr[6:5] == 2'd2 ? 9'h058 : 9'h177;
always @(posedge clk)
	if (own != 0) begin
		if (t[16:0] == 17'h10000) begin
			kr <= {kr[30:0], kr[31] ^ kr[21] ^ kr[1] ^ kr[0]};
			if (~ps2[9]) begin kc <= kr[4:2] == 3'd0 ? kmod : {2'b00, kr[15:9]}; ps2 <= {~ps2[10], 1'b1, kr[4:2] == 3'd0 ? kmod : {2'b00, kr[15:9]}}; end
			else ps2 <= {~ps2[10], 1'b0, kc};
		end
	end
	else if (ki < 20 && t == key_at) begin
		ps2 <= {~ps2[10], keys[ki]};
		ki  <= ki + 1;
	end
// one rewind while the tape plays
wire rewind = own != 0 ? (t[23:0] > 24'd16000000 && t[23:0] < 24'd16000100) :
	(t > key_at + 64'd48000 * 700) && (t < key_at + 64'd48000 * 701) && (ki == 20);

// the disk: a mount after the reset, and 512 bytes for each request of side b
reg  [1:0] mnt = 2'b00, ack = 2'b00;
reg [15:0] dn = 16'd0;
reg [31:0] lba = 32'd0;
reg        dwr = 1'b0, dir = 1'b0;
reg  [8:0] da = 9'd0;
reg  [7:0] dd = 8'd0;
wire       take = dir && dn >= 16'd300 && dn < 16'd300 + 16'd4096 && dn[2:0] == 3'd3;
always @(posedge clk) begin
	mnt[0] <= (disk_n != 0) && (t > 6000) && (t < 6100);
	dwr    <= 1'b0;
	if (dn == 16'd0) begin
		if (b_sd_rd[0] | b_sd_wr[0]) begin dn <= 16'd1; lba <= b_lba; dir <= b_sd_wr[0]; end
	end
	else begin
		dn <= dn + 16'd1;
		if (dn == 16'd200) ack[0] <= 1'b1;
		if (dn >= 16'd300 && dn < 16'd300 + 16'd4096 && dn[2:0] == 3'd4) begin
			da  <= (dn - 16'd300) >> 3;
			dd  <= disk[21'({lba[11:0], 9'd0}) + 21'((dn - 16'd300) >> 3)];
			dwr <= ~dir;
		end
		if (take) begin
			disk[21'({lba[11:0], 9'd0}) + 21'(da)] <= b_din;
		end
		if (dn == 16'd4500) ack[0] <= 1'b0;
		if (dn == 16'd5000) dn <= 16'd0;
	end
end

`define PORTS(P) (.clk(clk), .resetn(resetn), .av(machine == 1), .fm8(machine == 2), .tape_normal(normal != 0), .rewind(rewind), \
	.bootrom(2'd0), .ps2(ps2), .img_mounted(mnt), .sd_ack(ack), .img_size(64'(disk_n)), \
	.sd_buff_addr(da), .sd_buff_dout(dd), .sd_buff_wr(dwr), .sd_lba0(P``_lba), .sd_rd(P``_sd_rd), .sd_wr(P``_sd_wr), .sd_din(P``_din), \
	.hblank(P``_hb), .vblank(P``_vb), .hsync(P``_hs), .vsync(P``_vs), .ce_pix(P``_ce), .caps(P``_caps), .buzzer(P``_buz), \
	.motor(P``_mot), .turbo(P``_tur), .cin(P``_cin), .playing(P``_play), .tape_rd(P``_trd), .grb(P``_grb), .rgb(P``_rgb), \
	.psg(P``_psg), .fm(P``_fm), .tape_addr(P``_ta), .tape_pos(P``_pos));
side_a a `PORTS(a)
side_b b `PORTS(b)

`define CPU(S) S.u_core.u_MCPU.mc6809s_i0
`define SUB(S) S.u_core.u_SCPU.mc6809s_i0
`define SAME(X, Y, N) if ((X) !== (Y)) begin \
	bad = bad + 1; \
	$display("DIFF t=%0d (%0d us) %s: here %h, upstream %h; main %h %s, sub %h %s", t, t / 48, N, X, Y, \
		`CPU(b).ADDR, `CPU(b).RnW ? "rd" : "wr", `SUB(b).ADDR, `SUB(b).RnW ? "rd" : "wr"); end

// what must be seen, or the run has not tested it
integer n_fetch = 0, n_pix = 0, n_lit = 0, n_tape = 0, n_turbo = 0, n_disk = 0, n_irq = 0, n_firq = 0, n_nmi = 0, n_sirq = 0,
	n_key = 0, n_halt = 0, n_dwr = 0, n_buz = 0, n_psg = 0, n_fm = 0, n_kan = 0, n_mmr = 0, n_320 = 0, n_vw = 0, n_miss = 0;
// A beeper strobe that starts or ends on the very edge at which CLK0_3 rises: what upstream's TIMER then does hangs on the order of
// two events (fm7_beep_tb). From there until the two TIMERs hold the same state again the buzzer may differ; it is counted.
reg  s0_d = 1'b0, c03_d = 1'b0, meet_q = 1'b0;
integer n_race = 0, n_touch = 0, n_known = 0;
// The second case: one CPU's strobe ends on the edge at which the other's begins. They never overlap, but in upstream's simulator one
// moves an event before the other, and the pulse of no length between them loads the command.
reg  [1:0] stb_d = 2'b11;
wire [1:0] stb = {b.u_core.u_TIMER.WFD03n, b.u_core.u_TIMER.BUZZERn};
wire touch = (stb ^ stb_d) == 2'b11 && ^stb;
wire meet = ((b.u_core.u_TIMER.s0 != s0_d) & b.u_core.CLK0_3 & ~c03_d) | touch;
wire beep_race = meet | meet_q;
`define BEEP(S) {S.u_core.u_TIMER.cmd, S.u_core.u_TIMER.speaker, S.u_core.u_TIMER.single, S.u_core.u_TIMER.continuous, S.u_core.u_TIMER._1s}
wire beep_same = `BEEP(a) == `BEEP(b);
reg e_d = 1'b0, buz_d = 1'b0, kan_d = 1'b0;
reg [3:0] int_d = 4'd0;
reg [9:0] psg_d = 10'd0;
reg signed [15:0] fm_d = 16'd0;
`define NEED(C, L) if (own != 0 && ms >= 100 && (C) < (L)) begin n_miss = n_miss + 1; $display(`"FAIL too little: C is %0d, wanted %0d`", C, L); end
always @(posedge clk) begin
	`SAME(`CPU(a).ADDR, `CPU(b).ADDR, "main address")
	`SAME({`CPU(a).E, `CPU(a).Q, `CPU(a).RnW}, {`CPU(b).E, `CPU(b).Q, `CPU(b).RnW}, "main E Q RnW")
	`SAME({`CPU(a).nIRQ, `CPU(a).nFIRQ, `CPU(a).nHALT}, {`CPU(b).nIRQ, `CPU(b).nFIRQ, `CPU(b).nHALT}, "main IRQ FIRQ HALT")
	`SAME(`SUB(a).ADDR, `SUB(b).ADDR, "sub address")
	`SAME({`SUB(a).E, `SUB(a).Q, `SUB(a).RnW}, {`SUB(b).E, `SUB(b).Q, `SUB(b).RnW}, "sub E Q RnW")
	`SAME({`SUB(a).nNMI, `SUB(a).nIRQ, `SUB(a).nFIRQ, `SUB(a).nHALT}, {`SUB(b).nNMI, `SUB(b).nIRQ, `SUB(b).nFIRQ, `SUB(b).nHALT}, "sub NMI IRQ FIRQ HALT")
	if (`CPU(b).RnW == 1'b0) `SAME(`CPU(a).DOut, `CPU(b).DOut, "main write data")
	if (`SUB(b).RnW == 1'b0) `SAME(`SUB(a).DOut, `SUB(b).DOut, "sub write data")
	if (`CPU(b).E & `CPU(b).Q & `CPU(b).RnW) `SAME(`CPU(a).D, `CPU(b).D, "main read data")
	if (`SUB(b).E & `SUB(b).Q & `SUB(b).RnW) `SAME(`SUB(a).D, `SUB(b).D, "sub read data")
	`SAME({a_hb, a_vb, a_hs, a_vs, a_ce}, {b_hb, b_vb, b_hs, b_vs, b_ce}, "hblank vblank hsync vsync ce")
	`SAME(a_grb, b_grb, "grb")
	`SAME(a_rgb, b_rgb, "rgb")
	`SAME({a_psg, a_fm, a.u_core.u_TIMER.beep}, {b_psg, b_fm, b.u_core.u_TIMER.beep}, "psg fm beep")
	if (a_buz !== b_buz && beep_race) n_known = n_known + 1;
	else `SAME(a_buz, b_buz, "buzzer")
	s0_d <= b.u_core.u_TIMER.s0; c03_d <= b.u_core.CLK0_3; stb_d <= stb; n_touch = n_touch + touch;
	if (meet) begin meet_q <= 1'b1; n_race = n_race + 1; end else if (beep_same) meet_q <= 1'b0;
	`SAME({a_mot, a_tur, a_cin, a_play, a_trd, a_ta, a_pos}, {b_mot, b_tur, b_cin, b_play, b_trd, b_ta, b_pos}, "tape")
	`SAME({a_sd_rd, a_sd_wr, a_caps}, {b_sd_rd, b_sd_wr, b_caps}, "disk caps")
	if (b_sd_rd != 2'b00) `SAME(a_lba, b_lba, "lba")
	e_d <= `CPU(b).E;
	if (`CPU(b).E & ~e_d) n_fetch = n_fetch + 1;
	if (b_ce) n_pix = n_pix + 1;
	if (b_ce && (machine == 1 ? b_rgb != 24'd0 : b_grb != 3'd0)) n_lit = n_lit + 1;
	if (b_cin & b_play) n_tape = n_tape + 1;
	if (b_tur) n_turbo = n_turbo + 1;
	if (ack[0]) n_disk = n_disk + 1;
	if (~`CPU(b).nIRQ) n_irq = n_irq + 1;
	if (take) begin `SAME(a_din, b_din, "disk write") n_dwr = n_dwr + 1; end
	int_d <= {`CPU(b).nFIRQ, `SUB(b).nNMI, `SUB(b).nIRQ, `SUB(b).nFIRQ};
	n_firq = n_firq + (int_d[3] & ~`CPU(b).nFIRQ); n_nmi = n_nmi + (int_d[2] & ~`SUB(b).nNMI);
	n_sirq = n_sirq + (int_d[1] & ~`SUB(b).nIRQ);  n_key = n_key + (int_d[0] & ~`SUB(b).nFIRQ);
	if (~`SUB(b).nHALT) n_halt = n_halt + 1;
	buz_d <= b_buz; psg_d <= b_psg; fm_d <= b_fm; kan_d <= b.kanji_rd;
	n_buz = n_buz + (buz_d ^ b_buz); n_psg = n_psg + (psg_d != b_psg); n_fm = n_fm + (fm_d != b_fm); n_kan = n_kan + (b.kanji_rd & ~kan_d);
	if (b.u_core.u_AVMEM.MMR_ENABLED) n_mmr = n_mmr + 1;
	if (b.u_core.u_AVMEM.AV_MODE_320 & b_ce) n_320 = n_320 + 1;
	if (b.u_core.u_AVMEM.VRAM_WRITE) n_vw = n_vw + 1;
	if (bad >= LIMIT || t >= 64'd48000 * ms) begin
		$display("SEEN cycles %0d, pixels %0d, lit %0d, irq %0d, tape %0d, turbo %0d, disk %0d", n_fetch, n_pix, n_lit, n_irq, n_tape,
			n_turbo, n_disk);
		$display("SEEN firq %0d, sub nmi %0d irq %0d firq %0d, halted %0d, disk bytes written %0d, buzzer %0d, psg %0d, fm %0d, kanji %0d, mmr %0d, 320 %0d, main vram writes %0d",
			n_firq, n_nmi, n_sirq, n_key, n_halt, n_dwr, n_buz, n_psg, n_fm, n_kan, n_mmr, n_320, n_vw);
		`NEED(n_lit, 100000)
		`NEED(n_tape, 1000)
		`NEED(n_disk, 100000)
		`NEED(n_dwr, 256)
		`NEED(n_firq, 3)
		`NEED(n_nmi, 5)
		`NEED(n_sirq, 5)
		if (ms >= 1000) `NEED(n_key, 10)
		`NEED(n_halt, 10000)
		`NEED(n_kan, 5)
		if (normal == 0 && machine != 2) `NEED(n_turbo, 100000)
		if (machine != 2) `NEED(n_psg, 100)
		if (machine == 1) begin `NEED(n_fm, 1000) `NEED(n_mmr, 100000) `NEED(n_320, 100000) `NEED(n_vw, 100) end
		$display("SEEN beeper strobes at the edge of CLK0_3 %0d, or that touch %0d; clocks the buzzer differed for that %0d", n_race - n_touch, n_touch, n_known);
		if (bad != 0) $display("FAIL %0d differences at %0d us", bad, t / 48);
		else if (n_fetch < ms * 1000 || (machine != 2 && n_irq == 0) || n_miss != 0) $display("FAIL nothing ran, or too little");
		else $display("PASS %0d ms, machine %0d", ms, machine);
		$finish;
	end
end

endmodule

// The raster and pixel path alone, with a random picture, both modes, page and palette writes, for what BASIC does not use
module fm7_pix_tb(input wire clk);

reg [63:0] t = 64'd0;
reg [31:0] r [0:7];
integer    i, bad = 0, n320 = 0, npix = 0, nlit = 0;
initial for (i = 0; i < 8; i = i + 1) r[i] = 32'h1234567 * (2 * i + 1);
function automatic [31:0] next(input [31:0] x);
	x = x ^ (x << 13); x = x ^ (x >> 17); next = x ^ (x << 5);
endfunction
reg        rst_n = 1'b0, m320 = 1'b0, av = 1'b1, wt_n = 1'b1, plt_n = 1'b1, apal_n = 1'b1;
reg [15:0] addr = 16'd0;
reg  [7:0] data = 8'd0;
reg  [2:0] dpage = 3'b000;
`define RAST(P, M, PAL) \
	wire P``_sft, P``_step, P``_lod_n, P``_blk_n, P``_hs_n, P``_vs_n, P``_hb, P``_hbd, P``_vb; \
	wire [13:0] P``_ra, P``_ra0, P``_ra1; wire [2:0] P``_grb; wire [23:0] P``_rgb; wire [11:0] P``_code; \
	reg [95:0] P``_v; \
	M P``_m(.SRESETn(rst_n), .CLKSYS(clk), .SADDRBUS(16'd0), .SDATA(8'd0), .AV_MODE_320(m320), .AV_DISPLAY_PAGE(1'b0), \
		.AV_ACTIVE_PAGE(1'b0), .AV_OFFSET_FINE(1'b0), .SREGLn(1'b1), .SREGHn(1'b1), .SWTQEn(1'b1), .SREGADDR(16'd0), \
		.SREGDIN(8'd0), .SREGWEn(1'b1), .SADRSEL(1'b0), .SFTCLK(P``_sft), .SCLK1(), .SCLK2(), .SVRADRS(P``_ra), .SVRADRS0(P``_ra0), \
		.SVRADRS1(P``_ra1), .VRAM_OFFSET(), .VRAM_OFFSET0(), .VRAM_OFFSET1(), .SFTSTEP(P``_step), .SVIDEOCLK(), .SVSYNCn(P``_vs_n), \
		.SHSYNCn(P``_hs_n), .SVDHALT(), .SFTLODn(P``_lod_n), .SBLANKn(P``_blk_n), .SCSYNCn(), .SCASSEL(), .VBLANKn(P``_vb), \
		.HBLANKn(P``_hb), .HBLANK_DISP(P``_hbd)); \
	always @(posedge clk) P``_v <= {3{{P``_ra, 2'b01, P``_ra0, 2'b10} * 32'h9E3779B1}} ^ {64'd0, 18'd0, P``_ra1}; \
	PAL P``_p(.CLKSYS(clk), .SVDOFFn(1'b1), .SBLANKn(P``_blk_n), .SVDATAB(P``_v[7:0]), .SVDATAB3(P``_v[15:8]), .SVDATAR(P``_v[23:16]), \
		.SVDATAR3(P``_v[31:24]), .SVDATAG(P``_v[39:32]), .SVDATAG3(P``_v[47:40]), .SVDATAB2(P``_v[55:48]), .SVDATAB1(P``_v[63:56]), \
		.SVDATAB0(P``_v[71:64]), .SVDATAR2(P``_v[79:72]), .SVDATAR1(P``_v[87:80]), .SVDATAR0(P``_v[95:88]), .SVDATAG2(P``_v[12:5]), \
		.SVDATAG1(P``_v[28:21]), .SVDATAG0(P``_v[44:37]), .SFTCLK(P``_sft), .machine_av(av), .AV_MODE_320(m320), .SFTSTEP(P``_step), \
		.SFTLODn(P``_lod_n), .DPAGE1(dpage[0]), .DPAGE2(dpage[1]), .DPAGE3(dpage[2]), .MDATA(data), .PALDATA(), .MADDRBUS(addr), \
		.PLTREGn(plt_n), .AV_PALREGn(apal_n), .RDQEn(1'b1), .WTQEn(wt_n), .RESETBn(rst_n), .grb(P``_grb), .ANALOG_CODE(P``_code), \
		.ANALOG_RGB(P``_rgb));
`RAST(a, MB60H010, PAL)
`RAST(b, up_MB60H010, up_PAL)

always @(posedge clk) begin
	t <= t + 64'd1;
	for (i = 0; i < 8; i = i + 1) r[i] <= next(r[i]);
	rst_n <= (t > 5000);
	// a mode for each 4 ms, a register write each 16 clocks as a CPU cycle holds it
	if (t[17:0] == 18'd0) begin m320 <= r[0][3]; av <= r[0][3] | r[0][7]; dpage <= r[0][13] ? 3'b000 : r[0][12:10]; end
	if (t[3:0] == 4'd0) begin
		addr <= r[1][0] ? {12'hFD3, r[1][4:1]} : {13'h1FA7, r[1][3:1]};
		data <= r[1][15:8];
	end
	plt_n  <= ~((t[3:0] >= 4'd2) && addr[15:3] == 13'h1FA7);
	apal_n <= ~((t[3:0] >= 4'd2) && addr[15:4] == 12'hFD3 && ~addr[3]);
	// Colour RAM writes only where no pixel reads the same entry: in one clock the two are undefined on the DE10 as well
	wt_n   <= ~((t[3:0] >= 4'd6) && (t[3:0] < 4'd13) &&
	            (addr[15:3] == 13'h1FA7 || addr[2:0] < 3'd2 || (~b_blk_n && b_p.analog_index != 12'd0)));
end


always @(posedge clk) begin
	if ({a_sft, a_lod_n, a_blk_n, a_hs_n, a_vs_n, a_hb, a_hbd, a_vb, a_ra, a_grb, a_code, a_rgb} !==
	    {b_sft, b_lod_n, b_blk_n, b_hs_n, b_vs_n, b_hb, b_hbd, b_vb, b_ra, b_grb, b_code, b_rgb}) begin
		bad = bad + 1;
		$display("DIFF t=%0d x %0d y %0d 320 %b: grb %h %h code %h %h rgb %h %h", t, b_m.xx, b_m.yy, m320, a_grb, b_grb, a_code, b_code,
			a_rgb, b_rgb);
	end
	if (b_sft) npix = npix + 1;
	if (b_sft & m320) n320 = n320 + 1;
	if (b_rgb != 24'd0) nlit = nlit + 1;
	if (bad >= 20 || t == 64'd9600000) begin
		$display("SEEN pixels %0d, in 320 mode %0d, lit %0d", npix, n320, nlit);
		if (bad != 0) $display("FAIL %0d differences", bad);
		else if (n320 == 0 || nlit == 0) $display("FAIL nothing drawn");
		else $display("PASS the pixel path, 200 ms");
		$finish;
	end
end

endmodule

// The beeper of rtl/TIMER.v alone, with $FD03 writes and $D403 reads at random. The strobes keep off the edge of CLK0_3, where
// upstream's answer hangs on the order of two events (de25/NOTES.md, "The compare"); +RACE=1 lets them meet, and must differ.
module fm7_beep_tb(input wire clk);
integer race = 0, bad = 0, n_on = 0, n_tog = 0, n_meet = 0, hold_w = 0, hold_b = 0;
initial void'($value$plusargs("RACE=%d", race));
reg [63:0] t = 64'd0;
reg [31:0] r = 32'h1234567, q = 32'h89ABCDE;
function automatic [31:0] next(input [31:0] x);
	x = x ^ (x << 13); x = x ^ (x >> 17); next = x ^ (x << 5);
endfunction
wire rst_n = t > 1000;
// 4.8 MHz and the divider as CLKCTRL.v has them on each side
reg  [3:0] c = 4'd0;
reg        clk49 = 1'b0;
reg  [3:0] m93a = 4'd0, m93b = 4'd0;
wire       ev49;
de25_ev e49(.clk(clk), .s(clk49), .rise(ev49), .fall());
wire       ev03 = ev49 & (m93a == 4'd7);
always @(negedge clk) if (ev49) m93a <= m93a + 4'd1;
always @(posedge clk49) m93b <= m93b + 4'd1;
// the strobes: moved at an edge on the port's side half a clock later, as the CPUs' E and Q are
reg        wn = 1'b1, bn = 1'b1, wn_a = 1'b1, bn_a = 1'b1, wn_b = 1'b1, bn_b = 1'b1, tick = 1'b0;
reg  [7:0] d = 8'd0;
wire       meet = (c == 4'd0) && (m93b == 4'd7);           // CLK0_3 rises at this edge
always @(posedge clk) begin
	t <= t + 64'd1; r <= next(r); q <= next(q);
	c <= c == 4'd9 ? 4'd0 : c + 4'd1; clk49 <= c < 4'd5; tick <= ~tick;
	if (hold_w != 0) hold_w <= hold_w - 1;
	else if (race != 0 || !meet) begin
		if (wn) d <= {r[31] | r[30], r[29:23]} | {7'd0, r[22]};
		wn <= ~wn; hold_w <= wn ? 3 + r[1:0] : 40 + r[7:0];
	end
	if (hold_b != 0) hold_b <= hold_b - 1;
	else if (race != 0 || !meet) begin bn <= ~bn; hold_b <= bn ? 8 + q[2:0] : 20 + q[6:0]; end
end
always @(posedge tick or negedge tick) begin wn_b <= wn; bn_b <= bn; end    // one event after the clock, as a register on a derived clock
always @(negedge clk) begin wn_a <= wn_b; bn_a <= bn_b; end
wire a_s, b_s, a_n, b_n;
`define T(M, P, X) M P``_t(.CLKSYS(clk), .MDATABUS_in(d), .MDATABUS_out(), .WFD03n(wn_``P), .BUZZERn(bn_``P), .RESETBn(rst_n), .EB(1'b0), \
	.Z80W(1'b0), .REFGRVTn(1'b1), .ATTENTn(1'b1), .RFD04n(1'b1), .RFD05n(1'b1), .BUSY(1'b0), .SHALTACn(1'b1), .BREAKn(1'b1), \
	.EXTDETn(1'b1), .CLK0_3(m93``P[3]), X .SOUND(P``_s), .SCLKNMIn(P``_n), .DMAn(), .FIRQn());
`define COMMA ,
`T(TIMER, a, .EV0_3(ev03) `COMMA)
`T(up_TIMER, b, )
reg s_d = 1'b0, so = 1'b1;
always @(posedge clk) begin
	if ({a_s, a_n} !== {b_s, b_n}) begin
		bad = bad + 1;
		if (bad < 6) $display("DIFF t=%0d beeper %b %b, 20 ms %b %b", t, a_s, b_s, a_n, b_n);
	end
	s_d <= b_s; so <= wn | bn;
	n_tog = n_tog + (s_d ^ b_s); n_on = n_on + b_t.speaker; n_meet = n_meet + (~(wn | bn) & so);
	if (t == 64'd48000000) begin
		$display("SEEN strobes that meet %0d, speaker on %0d clocks, sound edges %0d", n_meet, n_on, n_tog);
		if (bad != 0) $display("FAIL %0d clocks differ", bad);
		else if (n_on < 100000 || n_tog < 20) $display("FAIL no beep");
		else $display("PASS the beeper, 1 s");
		$finish;
	end
end
endmodule
