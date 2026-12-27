// SPDX-License-Identifier: GPL-3.0-or-later
// ddram_a5.sv with tape.v behind the CPU divider of PET2001.sv: a download with a byte every GAP clocks, then the whole
// tape at DIV clocks a step. Every byte the tape takes must be the file's, and neither part may hang. (tb/de25/pet_bench.sh tape)
`timescale 1ns/1ps
module pet_tape_tb;
bit clk = 0; always #5 clk = ~clk;
localparam N = 400;
int DIV = 3, GAP = 5, errors = 0, taken = 0, t = 0;
byte unsigned file [N+20];
logic reset = 1, dl = 0, iwr = 0, iwait = 0, old_ready = 0, ce = 0; logic [24:0] ia = 0; logic [7:0] id = 0;
wire ready, trd, act; wire [24:0] ta; wire [7:0] td;
wire busy, drdy, drd, dwe; wire [7:0] bc, be; wire [28:0] da; wire [63:0] ddo, ddi;
pet_ddr ddr (.clk, .busy, .burstcnt(bc), .addr(da), .dout(ddo), .dout_ready(drdy), .rd(drd), .din(ddi), .be, .we(dwe));
ddram ram (.reset, .DDRAM_CLK(clk), .DDRAM_BUSY(busy), .DDRAM_BURSTCNT(bc), .DDRAM_ADDR(da), .DDRAM_DOUT(ddo),
	.DDRAM_DOUT_READY(drdy), .DDRAM_RD(drd), .DDRAM_DIN(ddi), .DDRAM_BE(be), .DDRAM_WE(dwe), .addr(28'(dl ? ia : ta)),
	.dout(td), .din(id), .we(dl && iwr), .rd(!dl && trd), .ready, .dout64());
tape tape (.reset, .clk, .ce_1m(ce), .ioctl_download(dl), .tape_pause(1'b0), .tape_audio(), .tape_active(act),
	.tape_rd(trd), .tape_addr(ta), .tape_data(td));
logic [6:0] cpu_div = 0;
always @(posedge clk) begin                     // as in PET2001.sv
	cpu_div <= (cpu_div == 7'(DIV - 1)) ? 7'd0 : cpu_div + 1'd1;
	ce <= ~(act & ~ready) && !cpu_div;
	old_ready <= ready;
	if (iwr) iwait <= 1; else if (iwait && ~old_ready && ready) iwait <= 0;
	if (ce && trd && act) begin taken++; if (td !== file[ta]) errors++; end
end
initial begin
	void'($value$plusargs("DIV=%d", DIV)); void'($value$plusargs("GAP=%d", GAP));
	foreach (file[k]) file[k] = 8'(1 + $urandom % 3);
	file[16] = 8'(N); file[17] = 8'(N >> 8); file[18] = 0; file[19] = 0;
	repeat (20) @(posedge clk); reset <= 0; repeat (20) @(posedge clk);
	dl <= 1; repeat (20) @(posedge clk);
	for (int k = 0; k < N+20; k++) begin
		ia <= 25'(k); id <= file[k]; iwr <= 1; @(posedge clk); iwr <= 0; repeat (GAP - 1) @(posedge clk);
		t = 0; while (iwait) begin @(posedge clk); if (++t > 100000) begin $display("FAIL pet_tape: the download hangs at %0d", k); $finish; end end
	end
	repeat (100) @(posedge clk); dl <= 0;
	t = 0; while (!act && t < 100000) begin @(posedge clk); t++; end
	t = 0; while (act && t < 20000000) begin @(posedge clk); t++; end
	if (act || taken < N + 7 || ddr.bad != 0) errors++;
	$display("%s pet_tape: DIV %0d GAP %0d, %0d bytes taken, %0d errors, %0d bad requests", errors == 0 ? "PASS" : "FAIL", DIV, GAP, taken, errors, ddr.bad);
	$finish;
end
endmodule
