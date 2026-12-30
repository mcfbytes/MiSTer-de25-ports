#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The two RAMs whose text changed, rtl/memory/dpram.sv and rtl/hiscore.v's dpram_hs, beside their DE10 text: random reads and writes on
# both ports, half of them on one address. dpram_hs differs in one clock: while one port writes the word the other reads, the reader gets
# the new word, not the old one (hiscore.v's reader waits longer than that). Both ports writing one word in one clock is left out.
# usage: tb/de25/psikyo_ram.sh   needs iverilog; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/psikyo_ram; mkdir -p "$O"
for s in 25 10; do
	d=; [ $s = 25 ] && d=-DMISTER_DE25
	sed -n '/^module dpram_hs/,/^endmodule/p' rtl/hiscore.v > "$O/hs.v"
	iverilog -E -g2012 $d -o "$O/p$s.v" rtl/memory/dpram.sv "$O/hs.v"
	cp "$O/p$s.v" "$O/m$s.sv"
done
sed -i -E 's/\bmodule (dpram|dpram_hs)\b/module \1_de10/' "$O/m10.sv"
cat > "$O/tb.sv" <<'VEOF'
`timescale 1ns/1ns
module tb;
reg clk = 0; always #5 clk = ~clk;
reg [15:0] d = 0, e = 0; reg [8:0] a = 0, b = 0; reg wl = 0, wh = 0, wa = 0, wb = 0;
wire [15:0] qa, qa10, qb, qb10; wire [7:0] ha, ha10, hb, hb10;
integer i, n = 0, f = 0, clash = 0;
dpram      #(.ADDR_WIDTH(9), .DATA_WIDTH(16)) u(.clk(clk), .a_addr(a), .a_wel(wl), .a_weh(wh), .a_wdata(d), .a_rdata(qa), .b_addr(b), .b_rdata(qb));
dpram_de10 #(.ADDR_WIDTH(9), .DATA_WIDTH(16)) v(.clk(clk), .a_addr(a), .a_wel(wl), .a_weh(wh), .a_wdata(d), .a_rdata(qa10), .b_addr(b), .b_rdata(qb10));
dpram_hs      #(.aWidth(9), .dWidth(8)) x(.clk(clk), .addr_a(a), .we_a(wa), .d_a(d[7:0]), .q_a(ha), .addr_b(b), .we_b(wb), .d_b(e[7:0]), .q_b(hb));
dpram_hs_de10 #(.aWidth(9), .dWidth(8)) y(.clk(clk), .addr_a(a), .we_a(wa), .d_a(d[7:0]), .q_a(ha10), .addr_b(b), .we_b(wb), .d_b(e[7:0]), .q_b(hb10));
initial begin
	for (i = 0; i < 512; i = i + 1) begin @(negedge clk); a = i; b = i ^ 1; d = i * 77; {wl, wh, wa} = 7; end
	for (i = 0; i < 200000; i = i + 1) begin
		@(negedge clk);
		if (i > 1) begin n = n + 1; if (qa !== qa10 || qb !== qb10 || ha !== (!wa && wb && a == b ? e[7:0] : ha10) || hb !== (!wb && wa && a == b ? d[7:0] : hb10)) f = f + 1; end
		d = $urandom; e = $urandom; a = $urandom % 64; b = $urandom % 2 ? a : $urandom % 64; {wl, wh, wa, wb} = $urandom;
		if (a == b && wa) wb = 0;
		if (a == b && (wl || wh || wa || wb)) clash = clash + 1;
	end
	if (f == 0 && n > 190000 && clash > 50000) $display("PASS psikyo_ram_tb: %0d clocks alike, %0d with a write to the word being read", n, clash); else $display("FAIL psikyo_ram_tb: %0d of %0d differ", f, n);
	$finish;
end
endmodule
VEOF
run() { iverilog -g2012 -s tb -o "$O/$1.vvp" "$2" "$O/m10.sv" "$O/tb.sv"; vvp -n "$O/$1.vvp" | grep '^PASS\|^FAIL' > "$O/$1.log"; }
fail=0; run alike "$O/m25.sv"; cat "$O/alike.log"; grep -q '^PASS' "$O/alike.log" || fail=1
fault() { sed -E "$2" "$O/m25.sv" > "$O/$1.sv"; cmp -s "$O/$1.sv" "$O/m25.sv" && { echo "FAIL fault $1: changes nothing"; fail=1; return; }
	run "$1" "$O/$1.sv"; if grep -q '^FAIL' "$O/$1.log"; then echo "ok   fault $1: $(cat "$O/$1.log")"; else echo "FAIL fault $1 was not seen"; fail=1; fi; }
fault lane 's/if \(a_weh\) bh\[a_addr\]/if (a_wel) bh[a_addr]/'
fault round 's/hb \? fb : rb/rb/'
[ $fail = 0 ] && echo "psikyo_ram: PASS" || { echo "psikyo_ram: FAIL"; exit 1; }
