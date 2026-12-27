// SPDX-License-Identifier: GPL-3.0-or-later
// fdc1772 under a program and a stand-in for Main (st_fdc.sh). Drive 0 has a .st image that is read and written, drive 1
// an MFMT or an SCP image whose track loaders share the link. Main looks at a request after a random time, takes drive,
// LBA and count then, as over the serial link, and transfers. Every byte the program reads and every block Main is asked
// for is checked. MODE 0: one thing at a time (upstream passes); 1: the program changes side and drive while a request
// stands, and works on drive 0 while drive 1 loads. All times are a tenth (CLK_EN, CLKCPU_KHZ).
`timescale 1ns/1ns

module tb;
parameter MODE = 0, SCP = 0, N = 60, SEED = 1;
reg clk = 0; always #5 clk = ~clk;
reg [1:0] c4 = 0; always @(posedge clk) c4 <= c4 + 1'd1;
integer sd = SEED;                              // one stream for Main's delays and the program's choices
function automatic integer rnd(input integer n); sd = sd * 1103515245 + 12345; rnd = ((sd >>> 8) & 32'h7fffff) % n; endfunction

reg  [1:0] sel_n = 2'b11, img_mounted = 0; reg side = 1, rstn = 0, img_mfmt = 0;
wire irq, drq; reg [1:0] ca = 0; reg cs = 0, rw = 1; reg [7:0] cdi = 0; wire [7:0] cdo;
reg [31:0] img_size = 0; wire [31:0] lba; wire [1:0] rd, wr; wire [5:0] cnt;
reg ack = 0, stb = 0; reg [12:0] ba = 0; reg [15:0] bo = 0; wire [15:0] bi;

fdc1772 #(.IMG_TYPE(1), .CLK_EN(16'd800), .CLKCPU_KHZ(3200)) u (.clkcpu(clk), .clk8m_en(c4 == 0), .floppy_drive(sel_n),
	.floppy_side(side), .floppy_reset(rstn), .floppy_step(), .floppy_motor(1'b0), .floppy_ready(), .irq(irq), .drq(drq),
	.cpu_addr(ca), .cpu_sel(cs), .cpu_rw(rw), .cpu_din(cdi), .cpu_dout(cdo), .img_mounted(img_mounted), .img_wp(2'b00),
	.img_ds(1'b0), .img_size(img_size), .img_mfmt(img_mfmt), .sd_lba(lba), .sd_rd(rd), .sd_wr(wr), .sd_blk_cnt(cnt),
	.sd_ack(ack), .sd_buff_addr(ba), .sd_dout(bo), .sd_din(bi), .sd_dout_strobe(stb));

// ---------------------------------------------------------------- the images and Main
reg [15:0] img [0:1440*256-1];                  // drive 0: 80 tracks, 2 sides, 9 sectors
initial for(int i = 0; i < 1440*256; i++) img[i] = 16'((i * 40503) ^ (i >> 7));
integer bad = 0, reads = 0, writes = 0, loads = 0, probes = 0, want = -1, served = 0, x_over = 0, moved = 0;
task automatic fail(input string s); begin bad++; if(bad < 12) $display("BAD %0t %s", $time, s); end endtask

function automatic [15:0] mf_word(input [31:0] l, input integer w);     // the MFMT server: part 0 tables, part 1 cells
	if(l[17:16] != 0 || l[16]) mf_word = 16'(w * 7 + l);
	else case(w) 0: mf_word = 16'h464D; 1: mf_word = 16'h544D; 2: mf_word = 1; 3: mf_word = 1; 4: mf_word = 16'd34464; 5: mf_word = 1;
		6: mf_word = 1; 'h20: mf_word = 0; 'h21: mf_word = 16'd32000; default: mf_word = 0; endcase
endfunction
function automatic [15:0] scp_word(input [31:0] l, input integer w);    // little-endian words of an SCP file
	int b, t; b = l * 256 + w; t = (b - 8) / 2;
	if(l < 4096) case(b) 0: scp_word = 16'h4353; 1: scp_word = 16'h0050; 2: scp_word = 16'h0200; 3: scp_word = 16'hA500; 4, 5, 6, 7: scp_word = 0;
		default: scp_word = (b < 344) ? (b[0] ? 16'((t + 16) * 2) : 16'h0000) : 0; endcase
	else if(l[7:0] == 0) case(w)                 // the track header: "TRK", two revolutions of index time, length, offset
		0: scp_word = 16'h5254; 1: scp_word = 16'h004B; 2: scp_word = 16'h1200; 3: scp_word = 16'h007A; 4: scp_word = 16'd9000; 5: scp_word = 0;
		6: scp_word = 16'd512; 7: scp_word = 0; 8: scp_word = 16'h1200; 9: scp_word = 16'h007A; 10: scp_word = 16'd9000; 11: scp_word = 0;
		12: scp_word = 16'd18944; default: scp_word = 0; endcase
	else scp_word = 16'h9001;
endfunction

initial begin : main_
	int d, w, l, c, words, isw; reg [15:0] v;
	forever begin
		@(posedge clk);
		if(|rd || |wr) begin
			repeat(1 + rnd(3) * rnd(4000)) @(posedge clk);
			if(!(|rd || |wr)) begin fail("a request went away unanswered"); continue; end
			if($countones({rd, wr}) != 1) fail($sformatf("two requests at once: rd %b wr %b", rd, wr));
			d = (rd[1] | wr[1]) ? 1 : 0; isw = |wr; l = lba; c = int'(cnt) + 1; words = c * 256;
			if(d == 0) begin
				if(l == 0 && c == 2 && !isw) probes++;          // scp_track looks for an SCP header
				else begin
					if(u.sd_lba_sec != want || sel_n[0]) moved++;   // the program is elsewhere by now
					if(c != 1) fail($sformatf("drive 0: %0d blocks", c));
					if(l != want) fail($sformatf("drive 0: LBA %h, the program meant %0d", lba, want));
					if(isw) writes++; else reads++;
				end
				if(l < 0 || l >= 1440) begin l = 0; end
			end else begin
				loads++;
				if(isw) fail("a write to drive 1");
				if(SCP ? !(l >= 4096 || (l == 0 && c == 2)) : !lba[31]) fail($sformatf("drive 1: LBA %h", lba));
			end
			@(posedge clk) ack <= 1;
			for(w = 0; w < words; w++) begin
				repeat(4) @(posedge clk);
				ba <= 13'(w);
				if(isw) begin repeat(4) @(posedge clk); if(d == 0) img[l*256+w] = bi; end
				else begin
					v = (d == 0) ? img[(l*256+w) % (1440*256)] : SCP ? scp_word(l, w) : mf_word(lba_at(l), w);
					bo <= v; stb <= 1; @(posedge clk) stb <= 0;
				end
			end
			repeat(4) @(posedge clk); ack <= 0; @(posedge clk);
			served++;
		end
	end
end
function automatic [31:0] lba_at(input integer l); lba_at = l; endfunction
always @(posedge clk) if((u.mt_sd_busy || u.sc_sd_busy) && u.sd_state != 0) x_over++;

// ---------------------------------------------------------------- the program
task put(input [1:0] a, input [7:0] d); begin
	@(posedge clk); ca <= a; cdi <= d; rw <= 0; cs <= 1; repeat(4) @(posedge clk); cs <= 0; rw <= 1; repeat(4) @(posedge clk);
end endtask
task get(input [1:0] a, output [7:0] d); begin
	@(posedge clk); ca <= a; rw <= 1; cs <= 1; repeat(4) @(posedge clk); d = cdo; cs <= 0; repeat(4) @(posedge clk);
end endtask
reg [7:0] st, by; integer trk [0:1];
task until_irq; integer t; begin t = 0; while(!irq && t < 20_000_000) begin @(posedge clk); t++; end if(!irq) fail("no interrupt"); get(0, st); end endtask
task drive(input integer d); begin sel_n = (d == 0) ? 2'b10 : 2'b01; end endtask
task seek(input integer d, input integer t); begin
	put(1, 8'(trk[d])); put(3, 8'(t)); put(0, 8'h1B); until_irq; trk[d] = t;
	get(1, by); if(by != 8'(t)) fail("track register");
end endtask
task rsec(input integer t, input integer s, input integer sec); integer n; begin
	want = t * 18 + (s ? 9 : 0) + sec - 1; side = !s; put(2, 8'(sec)); put(0, 8'h88); n = 0;
	while(!irq || drq) begin
		@(posedge clk);
		if(drq) begin get(3, by);
			if(n < 512 && by != (n[0] ? img[want*256 + n/2][15:8] : img[want*256 + n/2][7:0])) fail($sformatf("read lba %0d byte %0d: %h", want, n, by));
			n++; end
	end
	get(0, st); if(n != 512 || st[4:2] != 0) fail($sformatf("read lba %0d: %0d bytes, status %h", want, n, st));
end endtask
reg [7:0] wb [0:511];
task wsec(input integer t, input integer s, input integer sec); integer n; begin
	want = t * 18 + (s ? 9 : 0) + sec - 1; side = !s; put(2, 8'(sec)); put(0, 8'hA8); n = 0;
	for(int i = 0; i < 512; i++) wb[i] = 8'(rnd(256));
	while(!irq) begin @(posedge clk); if(drq && n < 512) begin put(3, wb[n]); n++; end
		// all bytes are in and Main has the request: a program that does not wait for the interrupt is elsewhere by now
		if(MODE == 1 && n == 512 && u.sd_state != 0) begin side = !side; if(rnd(2)) drive(1); n = 513; end
	end
	if(n == 513) n = 512;
	get(0, st); if(n != 512 || st[4:2] != 0) fail($sformatf("write lba %0d: %0d bytes, status %h", want, n, st));
end endtask
task wcheck; integer b; begin b = 0;
	for(int i = 0; i < 512; i++) if(wb[i] != (i & 1 ? img[want*256 + i/2][15:8] : img[want*256 + i/2][7:0])) b++;
	if(b != 0) fail($sformatf("write lba %0d: %0d bytes wrong in the image", want, b));
end endtask
task quiet; integer c; begin c = 0; while(c < 5000) begin @(posedge clk); c = (|rd || |wr || ack || u.mt_sd_busy || u.sc_sd_busy) ? 0 : c + 1; end end endtask // the link idle
task mount(input integer d, input integer m, input [31:0] size); begin
	img_mfmt = m[0]; img_size = size; @(posedge clk); img_mounted[d] <= 1; repeat(200) @(posedge clk); img_mounted[d] <= 0;
	repeat(60000) @(posedge clk);
end endtask

initial begin
	int s, t, k, w0;
	repeat(20) @(posedge clk); rstn = 1; repeat(20) @(posedge clk);
	mount(0, 0, 737280); mount(1, SCP ? 0 : 1, SCP ? 40000000 : 737280);
	trk[0] = 0; trk[1] = 0;
	drive(0); put(0, 8'h0B); until_irq; drive(1); put(0, 8'h0B); until_irq;
	if(MODE == 0) quiet;
	for(k = 0; k < N; k++) begin
		if(MODE == 1) begin                              // send drive 1 to load another track, then leave it
			drive(1); side = 1'(rnd(2)); seek(1, (trk[1] + 1 + rnd(3)) % 80); repeat(rnd(SCP ? 90000 : 12000)) @(posedge clk);
		end
		drive(0); put(1, 8'(trk[0]));                    // one track register serves both drives: the program sets it, as TOS does
		if(rnd(3) == 0) seek(0, rnd(80));
		t = trk[0]; s = rnd(2); w0 = served;
		if(rnd(2)) begin
			wsec(t, s, 1 + rnd(9));
			while(u.sd_state != 0) @(posedge clk);
			repeat(20) @(posedge clk); wcheck;
		end
		else rsec(t, s, 1 + rnd(9));
		if(MODE == 0) quiet;
	end
	$display("fdc mode %0d %s: sector reads %0d, writes %0d, probes %0d, drive 1 loads %0d, clocks with a sector waiting for a loader %0d, requests seen after the program moved on %0d, bad %0d",
		MODE, SCP ? "SCP" : "MFMT", reads, writes, probes, loads, x_over, moved, bad);
	if(bad == 0 && reads > N/4 && writes > N/4 && probes >= 1 && (MODE == 0 || (loads > N/2 && moved > N/8 && x_over > 0))) $display("PASS"); else $display("FAIL");
	$finish;
end
initial begin #(64'd40_000_000_000); $display("BAD the run did not end\nFAIL"); $finish; end
endmodule
