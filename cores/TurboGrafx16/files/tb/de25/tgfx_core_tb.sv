// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/tgfx_core.sh: the whole emu of TurboGrafx16.sv as the DE25 build reads it, on a strict SDRAM chip model, with
// a bench hps_io below that plays the host: the ROM download, a CD image mounted, CD commands answered over EXT_BUS
// and hps_ext, sectors, CD audio and subcode pushed at the mailbox's word rate. The CPU runs tgfx_prog.py's program.
`timescale 1ns/1ps
module tgfx_core_tb;
reg clk50 = 0;
always #10 clk50 = ~clk50;

wire [15:0] dq;
wire [12:0] sa;
wire  [1:0] ba;
wire        ql, qh, ncs, nwe, nras, ncas, sck, cke;
wire [15:0] al, ar;
wire  [7:0] vr, vg, vb;
wire        vde, vvs, vhs, cpix, cvid;
wire [383:0] hb;

emu emu(.CLK_50M(clk50), .RESET(1'b0), .HPS_BUS(hb), .SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_BA(ba), .SDRAM_DQML(ql), .SDRAM_DQMH(qh),
	.SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .SDRAM_CLK(sck), .SDRAM_CKE(cke),
	.AUDIO_L(al), .AUDIO_R(ar), .VGA_R(vr), .VGA_G(vg), .VGA_B(vb), .VGA_DE(vde), .VGA_VS(vvs), .VGA_HS(vhs),
	.CE_PIXEL(cpix), .CLK_VIDEO(cvid), .OSD_STATUS(1'b0));

tgfx_sdram_model #(.WLOG(16), .TCK(11640)) chip(.clk(sck), .a(sa), .ba(ba), .ncs(ncs), .nras(nras), .ncas(ncas), .nwe(nwe),
	.dqml(ql), .dqmh(qh), .dq(dq));

wire clk_sys = emu.clk_sys;

// --- every SDRAM read the CPU makes, against a copy kept from the writes: checked when the next cycle starts ---
reg   [7:0] shadow [0:(1<<23)-1];
reg         known  [0:(1<<23)-1];
integer     reads = 0, wrong = 0, cdwr = 0, gap = 0, k;
integer     gaps [0:63];
reg         pend = 0;
reg   [7:0] want;
reg  [24:0] pa;
wire [24:0] ra = emu.rom_rd ? {3'b000, emu.rom_rdaddr} : {3'b001, emu.cd_ram_a};
wire [24:0] wa = {3'b001, emu.cd_ram_a};
initial begin for (k = 0; k < (1<<23); k = k + 1) known[k] = 0; for (k = 0; k < 64; k = k + 1) gaps[k] = 0; end

integer tests = 0, bad_tests = 0, passes = 0, seen [0:15], last = 0;
initial for (k = 0; k < 16; k = k + 1) seen[k] = 0;
reg old_we = 0;
always @(posedge clk_sys) begin
	gap = gap + 1;
	if (emu.ioctl_wr && emu.cart_download) begin
		shadow[emu.romwr_a[22:0]] = emu.romwr_d[7:0]; shadow[emu.romwr_a[22:0] + 1] = emu.romwr_d[15:8];
		known[emu.romwr_a[22:0]] = 1; known[emu.romwr_a[22:0] + 1] = 1;
	end
	if (emu.reset | emu.cart_download) pend = 0;
	else if (emu.ce_rom) begin
		gaps[gap > 63 ? 63 : gap] = gaps[gap > 63 ? 63 : gap] + 1; gap = 0;
		if (pend) begin
			reads = reads + 1;
			if (emu.rom_sdata !== want) begin
				wrong = wrong + 1;
				if (wrong < 5) $display("%t: address %h read as %h, not %h", $time, pa, emu.rom_sdata, want);
			end
		end
		pend = (emu.rom_rd | emu.cd_ram_rd) && known[ra[22:0]]; want = shadow[ra[22:0]]; pa = ra;
		if (emu.cd_ram_wr) begin
			cdwr = cdwr + 1;
			shadow[wa[22:0]] = emu.cd_ram_do; known[wa[22:0]] = 1;
			if (emu.cd_ram_a == 22'h23E100) begin passes = passes + 1; end
			else if (emu.cd_ram_a[21:4] == 18'h23E00) begin
				tests = tests + 1; last = emu.cd_ram_a[3:0]; seen[last] = seen[last] + 1;
				if (emu.cd_ram_do !== 8'd1) begin bad_tests = bad_tests + 1; $display("test %0d: FAILED at %t", last, $time); end
				else if (seen[last] == 1) $display("test %0d: pass at %t", last, $time);
			end
		end
	end
end

// --- CD audio: each pushed sample pair leaves the FIFO once, in order (cd.vhd's full level is 1023/1024) ---
wire [31:0] cdda = {emu.cdda_sr, emu.cdda_sl};
reg  [31:0] cdda_q = 0;
integer     n_cdda = 0, bad_cdda = 0;
function automatic [31:0] faded(input [31:0] s); faded = {16'((s[31:16] * 32'd1023) >> 10), 16'((s[15:0] * 32'd1023) >> 10)}; endfunction
always @(posedge clk_sys) begin
	cdda_q <= cdda;
	if (cdda !== cdda_q && cdda !== 0) begin
		if (cdda !== faded(emu.hps_io.sample(n_cdda))) begin
			bad_cdda = bad_cdda + 1;
			if (bad_cdda < 4) $display("CD audio %0d: %h, not %h", n_cdda, cdda, faded(emu.hps_io.sample(n_cdda)));
		end
		n_cdda = n_cdda + 1;
	end
end

// --- refresh, picture ---
time    t_ref = 0, ref_max = 0, ref_load = 0, d;
integer frames = 0, lit = 0;
always @(posedge sck) if (chip.n_mode > 0 && {nras, ncas, nwe} == 3'b001) begin
	d = $time - t_ref;
	if (t_ref > 0 && emu.cart_download && d > ref_load) ref_load = d;
	if (t_ref > 0 && !emu.cart_download && d > ref_max) ref_max = d;
	t_ref = $time;
end
reg vvs_q = 0;
always @(posedge cvid) begin vvs_q <= vvs; if (vvs & ~vvs_q) frames = frames + 1; if (vde && {vr, vg, vb} != 0) lit = lit + 1; end

integer ms = 100;
initial begin
	void'($value$plusargs("ms=%d", ms));
	for (k = 0; k < ms; k = k + 1) #1000000;
	$display("reads %0d wrong %0d, CD RAM writes %0d, tests %0d failed %0d, whole passes %0d, sectors %0d, CD audio samples %0d wrong %0d",
		reads, wrong, cdwr, tests, bad_tests, passes, emu.hps_io.sectors, n_cdda, bad_cdda);
	$write("clk_sys between CPU cycles:"); for (k = 0; k < 64; k = k + 1) if (gaps[k] > 0) $write(" %0d:%0d", k, gaps[k]);
	$display("\nlongest time between REFRESHes %0d ns with the CPU running, %0d ns in the download; frames %0d, lit pixels %0d", ref_max, ref_load, frames, lit);
	chip.report("DE25");
	if (wrong + bad_tests + bad_cdda == 0 && passes > 0 && emu.hps_io.sectors > 0 && n_cdda == 900 &&
	    chip.v_trcd + chip.v_trp + chip.v_trc + chip.v_trfc + chip.v_trrd + chip.v_setup + chip.v_hold + chip.v_noact + chip.v_actopen +
	    chip.v_refopen + chip.v_dqclash + chip.v_trp_ref == 0 && ref_load < 7800) $display("PASS tgfx_core");
	else $display("FAIL tgfx_core");
	$finish;
end
endmodule


// The host, at hps_io's ports: only the ones emu connects. GAP: clk_sys from one ioctl_wr to the next (the mailbox: 7).
module hps_io #(parameter CONF_STR = "", WIDE = 0) (
	input  wire clk_sys, inout wire [383:0] HPS_BUS, output wire [1:0] buttons, output wire [127:0] status, input wire [15:0] status_menumask,
	output wire forced_scandoubler, output wire [15:0] sdram_sz, input wire new_vmode, inout wire [21:0] gamma_bus,
	output reg ioctl_download, output reg [15:0] ioctl_index, output reg ioctl_wr, output reg [26:0] ioctl_addr, output reg [15:0] ioctl_dout,
	input  wire ioctl_wait, input wire [31:0] sd_lba[1], input wire sd_rd, input wire sd_wr, output reg sd_ack, output reg [12:0] sd_buff_addr,
	output reg [15:0] sd_buff_dout, input wire [15:0] sd_buff_din[1], output reg sd_buff_wr, output reg img_mounted, output wire img_readonly,
	output reg [63:0] img_size, output wire [31:0] joystick_0, joystick_1, joystick_2, joystick_3, joystick_4,
	output wire [15:0] joystick_l_analog_0, joystick_r_analog_0, output wire [7:0] paddle_0, output wire [10:0] ps2_key,
	output wire [24:0] ps2_mouse, output wire [15:0] ps2_mouse_ext, inout wire [35:0] EXT_BUS);
assign buttons = 0, status = 0, forced_scandoubler = 0, sdram_sz = 0, gamma_bus[20:0] = 0, img_readonly = 0;
assign joystick_0 = 0, joystick_1 = 0, joystick_2 = 0, joystick_3 = 0, joystick_4 = 0, joystick_l_analog_0 = 0, joystick_r_analog_0 = 0;
assign paddle_0 = 0, ps2_key = 0, ps2_mouse = 0, ps2_mouse_ext = 0;

integer GAP = 7, EARLY = 0, sectors = 0, i, req_seen = 0;   // EARLY 1: status sent while the CPU reads; 2: before the sector
reg  [15:0] rom [0:16383];
reg  [15:0] ew = 0, rd = 0, tag = 0;
reg         es = 0, een = 0;
assign EXT_BUS[31:16] = ew;
assign EXT_BUS[34:33] = {een, es};
assign EXT_BUS[35]    = 1'b0;

function automatic [31:0] sample(input integer n);   // CD audio sample n, never zero and never the one before it
	sample = {16'(n * 7 + 1), 16'(n * 13 + 3)};
endfunction
integer pushed = 0;

task word(input [15:0] v);     // one file word, GAP clocks a word, as the link player strobes them
	begin
		ioctl_dout <= v; ioctl_wr <= 1; @(posedge clk_sys); ioctl_wr <= 0;
		repeat (GAP - 1) @(posedge clk_sys);
		while (ioctl_wait) @(posedge clk_sys);
		ioctl_addr <= ioctl_addr + 27'd2;
	end
endtask
task open(input [15:0] ix); begin ioctl_index <= ix; ioctl_addr <= 0; repeat (10) @(posedge clk_sys); ioctl_download <= 1; repeat (10) @(posedge clk_sys); end endtask
task shut; begin repeat (8) @(posedge clk_sys); ioctl_download <= 0; repeat (10) @(posedge clk_sys); end endtask
task ext(input [15:0] v);      // one EXT_BUS word (the serial link's pace is slower)
	begin
		ew <= v; es <= 1; @(posedge clk_sys); es <= 0; repeat (6) @(posedge clk_sys); rd = EXT_BUS[15:0];
	end
endtask
task cd_get(output integer req);
	begin
		een <= 1; repeat (4) @(posedge clk_sys); ext(16'h34); req = rd;
		for (i = 0; i < 7; i = i + 1) begin ext(0); if (i == 0) w0 = rd; if (i == 1) w1 = rd; tag = rd; end
		een <= 0; repeat (8) @(posedge clk_sys);
	end
endtask
reg [15:0] w0 = 0, w1 = 0;
task cd_set(input [15:0] v, input [15:0] flags);
	begin
		een <= 1; repeat (4) @(posedge clk_sys); ext(16'h35); ext(v); ext(flags); for (i = 0; i < 5; i = i + 1) ext(0);
		een <= 0; repeat (8) @(posedge clk_sys);
	end
endtask
task audio(input integer n);   // n sample pairs of CD audio, then a 98-byte subcode sector
	begin
		open(3); word(16'(n * 4));
		for (i = 0; i < n; i = i + 1) begin word(sample(pushed) & 16'hFFFF); word(sample(pushed) >> 16); pushed = pushed + 1; end
		shut;
		open(4); word(16'd98); word(16'h8000); for (i = 0; i < 48; i = i + 1) word(16'(i * 257)); shut;
	end
endtask

integer r;
initial begin
	void'($value$plusargs("gap=%d", GAP)); void'($value$plusargs("early=%d", EARLY));
	ioctl_download = 0; ioctl_wr = 0; ioctl_index = 0; ioctl_addr = 0; ioctl_dout = 0; sd_ack = 0; sd_buff_wr = 0; sd_buff_addr = 0; sd_buff_dout = 0;
	img_mounted = 0; img_size = 0;
	$readmemh("rom.hex", rom);
	#500000;                      // the PLL's lock and the SDRAM's init are over (emu holds its first command 381 us)
	open(0); for (r = 0; r < 16384; r = r + 1) word(rom[r]); shut;
	@(posedge clk_sys); img_size <= 1; img_mounted <= 1; @(posedge clk_sys); img_mounted <= 0;
	cd_get(req_seen);
	forever begin
		cd_get(r);
		if (r != req_seen) begin
			req_seen = r;
			if (tag[15:0] == 16'h0002) begin if (EARLY == 0) cd_set(16'h0000, 16'h0000); end           // the data has been read: status 0, message 0
			else if (tag[14:0] == 0) begin
				if (w0[7:0] != 8'h08 || w1 != 16'h3412) $display("FAIL CD command %h %h", w0, w1);
				#200000;
				if (EARLY == 2) cd_set(16'h0000, 16'h0000);
				open(2); word(16'd2048);
				for (r = 0; r < 1024; r = r + 1) word(rom[4096 + r]);
				shut; sectors = sectors + 1;
				if (EARLY == 1) cd_set(16'h0000, 16'h0000);
			end
		end
		// audio is topped up well inside the FIFO's 93 ms; not before the first sector: READ6 mutes and drains it
		else if (sectors > 0 && pushed < 900) audio(300);
		#50000;
	end
end
endmodule
