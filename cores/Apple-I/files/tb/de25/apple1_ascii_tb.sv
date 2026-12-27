// SPDX-License-Identifier: GPL-3.0-or-later
// Bench of rtl/ascii_input.v (tb/de25/apple1_ascii.sh): a download as hps_io makes it and the 6502's poll and read.
`timescale 1ns/1ps
module apple1_ascii_tb;
reg clk = 0;
always #20 clk = ~clk;

reg         rst = 1, dl = 0, cs = 1, address = 1;
reg   [7:0] data = 8'hEE;
reg  [15:0] addr = 0;
wire  [7:0] dout;
wire        ready;
ascii_input dut(.clk25(clk), .rst(rst), .key_clk(1'b1), .ioctl_download(dl), .textinput_dout(data),
	.textinput_addr(addr), .cs(cs), .address(address), .dout(dout), .data_ready(ready));

reg [31:0] lfsr = 32'h1ACE_B00C;
function automatic [7:0] pat(input integer i);   // a byte of the file: every seventh is a line feed
	pat = (i % 7 == 6) ? 8'h0A : (8'h20 + 8'((i * 13 + (i >> 8)) % 64));
endfunction
function automatic [6:0] seen(input integer i);
	seen = (pat(i) == 8'h0A) ? 7'h0D : 7'(pat(i));
endfunction

// the CPU: CYC clocks a bus cycle, the address still for all of them; the status, then the data once it is ready
localparam CYC = 5;
integer phase = 0, got = 0, wrong = 0, clocks = 0, len = 0;
reg [6:0] first = 0;
always @(negedge clk) begin
	clocks <= clocks + 1;
	if (phase == CYC - 1) begin
		phase <= 0;
		if (!rst && ready && address == 0) begin
			if (got == 0) first = dout[6:0];
			if (got < len && dout[6:0] !== seen(got)) wrong = wrong + 1;   // a repeated file shows in got
			got = got + 1;
		end
		address <= !(address && ready && dout[7]);
	end
	else phase <= phase + 1;
end

`ifdef RANDOM
reg [8:0] last = 0;
always @(negedge clk) if ({ready, dout} !== last) begin
	last <= {ready, dout};
	$display("BENCH %0d %b %02x", clocks, ready, dout);
end
`endif

// hps_io (sys/hps_io.sv, fio_block): download rises on address 0 with the last file's data, data and address move
// together, and at the end the address steps past the file as download falls
task load(input integer n);
	integer i;
	@(negedge clk); len = n; got = 0; wrong = 0; dl = 1; addr = 0;
	repeat (20) @(negedge clk);
	for (i = 0; i < n; i = i + 1) begin
		data = pat(i); addr = 16'(i);
		lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
		repeat (n > 1000 ? 1 : 5 + lfsr[1:0]) @(negedge clk);
	end
	repeat (12) @(negedge clk);
	dl = 0; addr = addr + 1'd1;
endtask

// a reset drops the last file's last byte, which the core keeps pending (de25/NOTES.md, "Upstream's", 2)
task reset;
	rst = 1; repeat (30) @(negedge clk); rst = 0; repeat (200) @(negedge clk);
endtask

// until the core has no more to give; ready follows the end of the download, so not in the same time step
integer t;
task drain;
	@(negedge clk); t = 0;
	while (ready && t < 50 * len + 200) begin @(negedge clk); t = t + 1; end
	repeat (100) @(negedge clk);
endtask

integer k;
initial begin
	repeat (50) @(negedge clk); rst = 0;
`ifdef RANDOM
	for (k = 0; k < 40; k = k + 1) begin
		load(k < 6 ? k + 1 : 1 + lfsr[8:0] + lfsr[14:8]);
		// most files run to their end; some are cut by the next download, some by a reset
		repeat (k % 5 == 3 ? 700 : 60 * len + 500) @(negedge clk);
		if (k % 7 == 5) reset;
	end
`else
	for (k = 0; k < 3; k = k + 1) begin
		reset;
		load(k == 0 ? 8193 : k == 1 ? 65535 : 65536);
		drain;
		if (!ready && got == len - 1 && wrong == 0) $display("BENCH OK %0d bytes, %0d read", len, got);
		else $display("BENCH BAD %0d bytes: %0d read, %0d wrong, ready %b", len, got, wrong, ready);
	end
	// two files with no reset between them: the first one's last byte comes before the second one's first
	reset; load(10); drain; load(10); drain;
	if (!ready && got == 10 && first == seen(9)) $display("BENCH PENDING OK");
	else $display("BENCH PENDING BAD: %0d read, first %02x, ready %b", got, first, ready);
`endif
	$display("BENCH end");
	$finish;
end
endmodule
