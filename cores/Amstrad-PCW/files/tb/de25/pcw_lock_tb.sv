// SPDX-License-Identifier: GPL-3.0-or-later
// emu, whole (tb/de25/pcw_lock.sh), built once from upstream's text and once from the DE25-Nano's: the program of pcw_lock.py
// runs with random keys, mouse moves, joysticks and menu settings, and a DSK and an EDSK that are read and written.
// Each 65536 clocks one LOCK line has five sums: the Z80's bus, the picture, the sound, the disk requests, the SDRAM's pins.
`timescale 1ps/1ps
`ifdef MISTER_DE25
module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1, output wire locked);
assign outclk_0 = pcw_lock_tb.clk;
assign outclk_1 = pcw_lock_tb.ckp;
assign locked = pcw_lock_tb.lock;
endmodule
`else
module pll(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = pcw_lock_tb.clk;
assign locked = pcw_lock_tb.lock;
endmodule
`ifdef PCW_A5_SDRAM
// upstream's ports around this board's controller, so that both texts have the same memory timing
module sdram(input init, input clk, inout [15:0] SDRAM_DQ, output [12:0] SDRAM_A, output SDRAM_DQML, SDRAM_DQMH, output [1:0] SDRAM_BA,
	output SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS, SDRAM_CKE, SDRAM_CLK, input [24:0] addr, output [7:0] dout, input [7:0] din,
	input we, rd, output ready);
sdram_a5 ram(.*);
assign SDRAM_CLK = pcw_lock_tb.ckp;
endmodule
`else
module altddio_out #(parameter extend_oe_disable = "", intended_device_family = "", invert_output = "", lpm_hint = "", lpm_type = "",
	oe_reg = "", power_up_high = "", width = 1) (input datain_h, datain_l, outclock, aclr, aset, oe, outclocken, sclr, sset, output dataout);
assign dataout = outclock ? datain_h : datain_l;
endmodule
`endif
`endif
module de25_sdram_clk(input wire clk, output wire SDRAM_CLK);
assign SDRAM_CLK = clk;
endmodule

module pcw_lock_tb;
localparam integer T = 15624;
reg clk = 0, ckp = 0, c50 = 0, lock = 0;
always #(T/2) clk = ~clk;
initial begin #(T/2 + 11500); forever begin ckp = 1; #(T/2); ckp = 0; #(T/2); end end   // de25/core_mhz
always #10000 c50 = ~c50;
initial #1003000 lock = 1;

reg         ioctl_download = 0, ioctl_wr = 0, sd_buff_wr = 0;
reg  [26:0] ioctl_addr = 0;
reg   [7:0] ioctl_dout = 0, sd_buff_dout = 0;
reg  [15:0] ioctl_index = 0;
reg [127:0] status = 1;
reg  [10:0] ps2_key = 0;
reg  [24:0] ps2_mouse = 0;
reg  [31:0] joystick_0 = 0, joystick_1 = 0;
reg   [1:0] img_mounted = 0, sd_ack = 0;
localparam integer TRACK = 32'h1300, SIZE = 32'h100 + 2 * TRACK;   // two tracks of 9 sectors
reg  [63:0] img_size = 64'(SIZE);
reg  [13:0] sd_buff_addr = 0;
wire [31:0] sd_lba [0:1];
wire  [1:0] sd_rd, sd_wr;
wire  [7:0] sd_buff_din [0:1];

wire [15:0] DQ, AL, AR; wire [12:0] A, ARX, ARY; wire [1:0] BA, SL; wire DQML, DQMH, nCS, nCAS, nRAS, nWE, CKE, SCK;
wire  [7:0] R, G, B; wire HS, VS, DE, CE, LED, LEDU;
emu dut(.CLK_50M(c50), .RESET(1'b0), .HDMI_WIDTH(12'd1280), .HDMI_HEIGHT(12'd720), .SDRAM_CLK(SCK), .SDRAM_CKE(CKE), .SDRAM_A(A), .SDRAM_BA(BA),
	.SDRAM_DQ(DQ), .SDRAM_DQML(DQML), .SDRAM_DQMH(DQMH), .SDRAM_nCS(nCS), .SDRAM_nCAS(nCAS), .SDRAM_nRAS(nRAS), .SDRAM_nWE(nWE),
	.VGA_R(R), .VGA_G(G), .VGA_B(B), .VGA_HS(HS), .VGA_VS(VS), .VGA_DE(DE), .CE_PIXEL(CE), .VGA_SL(SL), .VIDEO_ARX(ARX), .VIDEO_ARY(ARY),
	.AUDIO_L(AL), .AUDIO_R(AR), .LED_USER(LEDU), .LED_DISK(LED));

// ---- the chip: CL2, single words (pcw_sdram_model.sv is the strict one)
`ifdef PCW_OWN_SDRAM
localparam integer TD = 12000;   // that controller takes the word half a clock later than its chip's clock would allow at 7000
`else
localparam integer TD = 7000;
`endif
reg [15:0] chip [0:(1<<20)-1];   // 8192 rows, 128 columns: 2 MB of bank 0
reg [12:0] row = 0;
reg [15:0] d1 = 0, d2 = 0;
reg        r1 = 0, r2 = 0;
wire [19:0] ma = {row, A[6:0]};
integer     ramrd = 0, ramwr = 0;
always @(posedge SCK) begin
	r1 <= 0; r2 <= #(TD) r1; d2 <= #(TD) d1;
	if (!nCS) case ({nRAS, nCAS, nWE})
		3'b011: row <= A;
		3'b101: begin r1 <= 1; d1 <= chip[ma]; ramrd <= ramrd + 1; end
		3'b100: begin if (!DQML) chip[ma][7:0] <= DQ[7:0]; if (!DQMH) chip[ma][15:8] <= DQ[15:8]; ramwr <= ramwr + 1; end
		default: ;
	endcase
end
assign DQ = r2 ? d2 : 16'hzzzz;

// ---- the host's side of the disks: one request at a time, a different wait each time
integer     dv, si, blocks = 0, wblocks = 0; reg dir;
reg  [22:0] rs = 23'h5A5A5;
function [22:0] nx(input [22:0] v); nx = {v[21:0], v[22] ^ v[17]}; endfunction
reg [7:0] img [0:1][0:16383];
function [7:0] pat(input integer d, input integer i); pat = 8'(i * 7 + i / 256 * 13 + d * 101 + 5); endfunction
initial begin : images
	integer d, i, t, s, b;
	for (d = 0; d < 2; d = d + 1) begin
		for (i = 0; i < 16384; i = i + 1) img[d][i] = pat(d, i);
		for (i = 0; i < 256; i = i + 1) img[d][i] = 0;
		img[d][0] = d == 1 ? "E" : "M";
		img[d][8'h30] = 2; img[d][8'h31] = 1;                                     // tracks, sides
		if (d == 0) begin img[d][8'h32] = 8'h00; img[d][8'h33] = 8'h13; end       // DSK: one track size
		else begin img[d][8'h34] = 8'h13; img[d][8'h35] = 8'h13; end             // EDSK: one a track
		for (t = 0; t < 2; t = t + 1) begin
			b = 32'h100 + t * TRACK;
			for (i = 0; i < 256; i = i + 1) img[d][b + i] = 0;
			img[d][b + 32'h10] = 8'(t); img[d][b + 32'h14] = 2; img[d][b + 32'h15] = 9; img[d][b + 32'h16] = 8'h4e;
			for (s = 0; s < 9; s = s + 1) begin
				img[d][b + 32'h18 + s * 8] = 8'(t);
				img[d][b + 32'h1a + s * 8] = 8'(32'hc1 + s);
				img[d][b + 32'h1b + s * 8] = 2;
				if (d == 1) img[d][b + 32'h1f + s * 8] = 2;                       // EDSK: length 0x200
			end
		end
	end
end

initial forever begin
	@(posedge clk);
	if (|{sd_rd, sd_wr} && !status[0]) begin
		dv = (sd_rd[0] | sd_wr[0]) ? 0 : 1; dir = sd_wr[dv];
		rs = nx(nx(nx(rs))); repeat (200 + {20'd0, rs[11:0]}) @(posedge clk);
		sd_ack[dv] <= 1; repeat (8) @(posedge clk);
		for (si = 0; si < 512; si = si + 1) begin
			sd_buff_addr <= 14'(si); sd_buff_dout <= img[dv][{sd_lba[dv][4:0], 9'(si)}];
			if (dir) begin repeat (4) @(posedge clk); img[dv][{sd_lba[dv][4:0], 9'(si)}] = sd_buff_din[dv]; end
			else begin sd_buff_wr <= 1; @(posedge clk); sd_buff_wr <= 0; repeat (3) @(posedge clk); end
		end
		repeat (8) @(posedge clk); sd_ack <= 0; blocks = blocks + 1; if (dir) wblocks = wblocks + 1;
		repeat (100) @(posedge clk);
	end
end

// ---- sums and counts, half a clock after the edge
reg [63:0] s [0:4];
reg [31:0] cyc = 0; reg go = 0;
integer    m1s = 0, passes = 0, err = 0, ints = 0, nmis = 0, pix = 0, frames = 0, snd = 0, modes = 0, waits = 0, fakes = 0, j;
integer    trace = 0;                                // +trace=N prints that many accesses to the disk controller
integer    a9 = 0, a9c = 0, lost = 0, acc_n = 0, acc_min = 0; reg acc_ce = 0;
reg        io2 = 0, wr_d = 1, m1_d = 0, io_d = 0, vs_d = 0, in_d = 0, nm_d = 0, rd_d = 1; reg [31:0] al_d = 0; reg [7:0] di_d = 0;
wire       ioc5 = !dut.pcw_core.cpuiorq && !dut.pcw_core.cpuwr && dut.pcw_core.cpua[7:0] == 8'hc5;
initial for (j = 0; j < 5; j = j + 1) s[j] = 64'd1;
task add(input integer k, input [63:0] v); s[k] = ({s[k][62:0], s[k][63]} ^ v) * 64'h9E3779B97F4A7C15; endtask
always @(negedge clk) if (go) begin
	cyc <= cyc + 1;
	// a byte read counts as it is when RD ends: a slower memory may show it later
	add(0, {27'd0, dut.pcw_core.cpua, dut.pcw_core.cpudo, !rd_d && dut.pcw_core.cpurd ? di_d : 8'd0, dut.pcw_core.cpum1, dut.pcw_core.cpumreq,
		dut.pcw_core.cpuiorq, dut.pcw_core.cpurd, dut.pcw_core.cpuwr});
	add(1, {CE, HS, VS, DE, SL, CE ? {R, G, B} : 24'd0, 8'd0, ARX, ARY});
	add(2, {30'd0, LED, LEDU, AL, AR});
	add(3, {28'd0, sd_rd, sd_wr, |{sd_rd[0], sd_wr[0]} ? sd_lba[0][15:0] : 16'd0, |{sd_rd[1], sd_wr[1]} ? sd_lba[1][15:0] : 16'd0});
	add(4, {45'd0, nCS, nRAS, nCAS, nWE, BA, A});
	if (cyc[15:0] == 16'hffff) $display("LOCK %0d %h %h %h %h %h", cyc >> 16, s[0], s[1], s[2], s[3], own != 0 ? 64'd0 : s[4]);
	rd_d <= dut.pcw_core.cpurd; di_d <= dut.pcw_core.cpudi;
	if (dut.pcw_core.cpua[7:1] == 0 && !rd_d && dut.pcw_core.cpurd && io2 && trace > 0 && (dut.pcw_core.cpua[0] || di_d != 8'h80 && di_d != 8'h90 && di_d[7])) begin
		trace <= trace - 1; $display("TRACE %0t in  %0d %h", $time, dut.pcw_core.cpua[0], di_d); end
	if (dut.pcw_core.cpua[7:1] == 0 && !wr_d && dut.pcw_core.cpuwr && io2 && trace > 0) begin trace <= trace - 1; $display("TRACE %0t out %0d %h", $time, dut.pcw_core.cpua[0], dut.pcw_core.cpudo); end
	// an access to the disk controller (4 and 8 MHz: straight to it) that ends before the controller's clock enable has come
	if (!dut.pcw_core.fdc_slow) begin
		if (dut.pcw_core.fdc_access) begin acc_n <= acc_n + 1; acc_ce <= acc_ce | dut.pcw_core.disk_ce; end
		else begin acc_n <= 0; acc_ce <= 0; if (acc_n != 0 && !acc_ce) lost <= lost + 1; if (acc_n != 0 && (acc_n < acc_min || acc_min == 0)) acc_min <= acc_n; end
	end
	wr_d <= dut.pcw_core.cpuwr; io2 <= !dut.pcw_core.cpuiorq;
	m1_d <= dut.pcw_core.cpum1; io_d <= ioc5; vs_d <= VS; al_d <= {AL, AR}; in_d <= dut.pcw_core.int_sig; nm_d <= dut.pcw_core.nmi_sig;
	if (m1_d && !dut.pcw_core.cpum1) m1s <= m1s + 1;
	if (ioc5 && !io_d) begin if (dut.pcw_core.cpudo == 8'h5a) passes <= passes + 1; else if (err == 0) err <= {24'd0, dut.pcw_core.cpudo}; end
	if (!rd_d && dut.pcw_core.cpurd && io2 && dut.pcw_core.cpua[7:0] == 8'ha9) begin a9 <= a9 + 1; if (dut.pcw_core.dk_card && di_d != 0) a9c <= a9c + 1; end
	if (in_d && !dut.pcw_core.int_sig) ints <= ints + 1;
	if (nm_d && !dut.pcw_core.nmi_sig) nmis <= nmis + 1;
	if (VS && !vs_d) frames <= frames + 1;
	if (CE && DE && {R, G, B} != 0) pix <= pix + 1;
	if ({AL, AR} != al_d) snd <= snd + 1;
	if (dut.pcw_core.sdram_wait) waits <= waits + 1;
	modes <= modes | (1 << dut.pcw_core.video_mode); fakes <= fakes | (1 << status[27:26]);
end

`ifdef MISTER_DE25
`define RAM dut.pcw_core.main_mem.ram.mem
`else
`define RAM dut.pcw_core.main_mem.mem
`endif
reg [7:0]  prog [0:1535];
string     f;
integer    ms = 100, speed = 0, memory = 3, model = 0, scale = 0, seed = 1, own = 0, n, k;
reg [22:0] q = 23'h1234;
initial begin
	void'($value$plusargs("ram=%s", f)); void'($value$plusargs("ms=%d", ms)); void'($value$plusargs("speed=%d", speed));
	void'($value$plusargs("mem=%d", memory)); void'($value$plusargs("model=%d", model)); void'($value$plusargs("scale=%d", scale));
	void'($value$plusargs("seed=%d", seed)); void'($value$plusargs("own=%d", own)); void'($value$plusargs("trace=%d", trace));
	$readmemh(f, prog); prog[16'h3fe] = 8'(seed); prog[16'h3fd] = 8'(model); prog[16'h3fb] = 0; q = 23'(seed * 7919 + 77);
	#1;
	for (n = 0; n < 262144; n = n + 1) `RAM[n] = n < 1536 ? prog[n] : 8'((n * 40503) >> 11) ^ 8'(n * 13);
	status[4] = 1'(model); status[3:1] = 3'(scale); status[16:15] = 2'(memory); status[9:8] = 2'(speed); status[17] = 1; status[12:10] = 1;
	#400000000 @(posedge clk);                             // both SDRAM controllers are ready long before
	// a palette, over the download port
	ioctl_index <= 3; ioctl_download <= 1; repeat (10) @(posedge clk);
	for (n = 0; n < 16; n = n + 1) begin
		ioctl_addr <= 27'(n); ioctl_dout <= 8'(n * 29 + 7); ioctl_wr <= 1; @(posedge clk); ioctl_wr <= 0; repeat (3) @(posedge clk);
	end
	ioctl_download <= 0; repeat (100) @(posedge clk);
	status[0] <= 0; go <= 1;                             // the machine starts, in both texts at this clock
	repeat (96000) @(posedge clk);
	for (n = 0; n < 2; n = n + 1) begin
		img_mounted[n] <= 1; repeat (500) @(posedge clk); img_mounted[n] <= 0; repeat (20000) @(posedge clk);
	end
	`RAM[18'h3fb] = 1;
	for (n = 0; n < ms * 10; n = n + 1) begin            // every 0.1 ms a key, a mouse move or a joystick
		repeat (6400) @(posedge clk); q = nx(nx(nx(nx(nx(q)))));
		case (q[1:0])
			0, 1: ps2_key <= {~ps2_key[10], q[10], q[11], q[9:2]};
			2: ps2_mouse <= {~ps2_mouse[24], q[22:2], 3'd0};
			3: begin joystick_0[7:0] <= q[9:2]; joystick_1[7:0] <= q[17:10]; end
		endcase
		if (n % 50 == 49) begin                          // each 5 ms other settings; negative sync adjustments differ on purpose
			status[12:10] <= q[4:2]; status[14:13] <= q[6:5]; status[6:5] <= q[8:7]; status[27:26] <= q[9] ? 2'd2 : q[11:10];
			status[45:42] <= {1'b0, q[14:12]}; status[49:46] <= {1'b0, q[17:15]}; status[23:20] <= q[21:18];
			if (speed == 4) status[9:8] <= q[6:5] ^ q[13:12];
		end
		if (n % 400 == 399) status[7] <= ~status[7];     // PAL, NTSC
		if (n == ms * 6) begin                           // the menu's reset, once, with no block on its way
			while (|{sd_rd, sd_wr, sd_ack}) @(posedge clk);
			status[0] <= 1; repeat (5000) @(posedge clk); status[0] <= 0;
		end
	end
	$display("COUNT opcodes %0d interrupts %0d NMI %0d passes %0d blocks %0d written %0d frames %0d pixels %0d sound %0d SDRAM reads %0d writes %0d, Z80 held for it %0d clocks, modes %b colours %b sound card reads %0d, second card %0d, lost disk accesses %0d, shortest %0d clocks",
		m1s, ints, nmis, passes, blocks, wblocks, frames, pix, snd, ramrd, ramwr, waits, modes[4:0], fakes[3:0], a9, a9c, lost, acc_min);
	if (err != 0) $display("FAIL the program's test %0d", err);
	else if (passes * 60 > ms && ints > ms / 25 && nmis > 0 && blocks > 8 && wblocks > 1 && frames >= ms / 21 && pix > ms * 500 && snd > ms * 5
		&& (memory == 0 || ramrd > 100 && ramwr > 100) && modes[4:0] != 1 && a9c > 0) $display("PASS");
	else $display("FAIL the program did too little");
	$finish;
end
endmodule
