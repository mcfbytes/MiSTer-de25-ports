// SPDX-License-Identifier: GPL-3.0-or-later
// The order rules of sys/de25/ddr_ll.sv for a bench's DDR model (cdi_rows_tb.sv). A read of one 32-byte
// line waits for a write not yet answered to that line, a longer one for any in its 4 KiB block, one that leaves its
// block for all; reads behind it wait too; a write waits for the reads before it. Behaviour only: no FIFOs, no AXI.
module cdi_ll_rule #(
	parameter LAT  = 35,                // clocks, a read's start to its first word
	parameter WLAT = 35                 // clocks, a write's start to its answer: no board figure
) (
	input  wire         clk,
	input  wire         rd,             // a command is taken in this clock
	input  wire         wr,
	input  wire  [28:0] addr,           // 8-byte words
	input  wire   [7:0] n,
	output longint      wait_n,         // clocks from now to the read's first word
	output bit          hit,            // the read waits for a write
	output bit          busy            // no command is taken
);
longint    now = 0, rd_start = 0, rd_end = 0, wr_end = 0;
bit [26:0] ln [16];
longint    te [16];
bit  [3:0] wp = 0;

wire [26:0] l = addr[28:2];
wire  [9:0] beats = (10'(addr[1:0]) + 10'(n) + 10'd3) >> 2;
wire        leaves = 10'(l[6:0]) + beats > 10'd128;
function automatic bit [9:0] blk(input bit [26:0] a);
	return a[16:7] ^ a[26:17];
endfunction

longint start;
int     open_n;
always_comb begin
	hit = 0;
	open_n = 0;
	for (int i = 0; i < 16; i++) if (te[i] > now) begin
		open_n++;
		if (leaves || (blk(ln[i]) == blk(l) && (beats > 10'd1 || ln[i][6:0] == l[6:0]))) hit = 1;
	end
	start = now > rd_start ? now : rd_start;
	if (hit && wr_end > start) start = wr_end;
	wait_n = start + LAT - now;
	busy = open_n >= 12;                // ddr_ll's own limit
end

wire       [3:0] lastp = wp - 4'd1;
longint          t_w;
// 6: ddr_ll keeps a line open that long for its next word
always_comb begin
	t_w = now + 6 > rd_end ? now + 6 : rd_end;
	t_w = t_w + WLAT > wr_end ? t_w + WLAT : wr_end;
end
always @(posedge clk) begin
	now <= now + 1;
	if (rd) begin
		rd_start <= start;
		rd_end   <= start + LAT + 64'(n);
	end
	if (wr) begin
		wr_end <= t_w;
		if (te[lastp] > now && ln[lastp] == l) te[lastp] <= t_w;
		else begin
			ln[wp] <= l;
			te[wp] <= t_w;
			wp     <= wp + 4'd1;
		end
	end
end
endmodule
