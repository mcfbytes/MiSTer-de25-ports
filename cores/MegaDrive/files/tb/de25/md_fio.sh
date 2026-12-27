#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A cartridge download at the OCRAM player's pace: cartridge.sv's own download block (cut out here), de25/rtl/sdram_a5.sv
# and the strict chip model, fed as docs/OCRAM_MAILBOX.md says: a word every GAP clk_sys, the next one held back by an
# ioctl_wait that is up GAP - 3 clocks after a word. MD words and SMS bytes (two SDRAM words each), GAP 4 and 6.
# usage: tb/de25/md_fio.sh   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/md_fio.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
tr -d '\r' < rtl/cartridge.sv | awk '/^always @\(posedge clk\) begin$/ && !n { n = 1 } n { print } n && /^end$/ { exit }' > "$out/dl.vh"
grep -q 'cart_dl_wait <= 1;' "$out/dl.vh" && [ "$(tail -1 "$out/dl.vh")" = end ] || { echo "FAIL md_fio: cartridge.sv's download block not found"; exit 1; }
cat > "$out/tb.sv" <<'SV'
`timescale 1ps/1ps
module tb;
parameter integer GAP = 6, MS = 0, N = 6000, SEED = 1, LAZY = 0;
reg clk_ram = 0, clk = 0;
initial forever begin #4656 clk_ram = 1; #4656 clk_ram = 0; end
always @(posedge clk_ram) clk = ~clk;
reg clk_ph = 0; always @(clk_ram) clk_ph <= #6200 clk_ram;
reg reset = 0, cart_dl = 0, cart_ms = MS, cart_dl_wr = 0, cart_dl_wait = 0, cart_wr_addr0 = 0, rom_wr = 0;
reg [26:0] cart_wr_addr = 0; reg [24:1] rom_mask = 0; reg [25:1] rom_sz = 0; reg [15:0] cart_dl_data = 0;
wire rom_wrack;
`include "dl.vh"
wire [15:0] dq, dqc; wire [12:0] sa; wire [1:0] sba; wire dl, dh, cs, we, ras, cas;
reg init = 1; initial #100000 init = 0;
sdram #(.INIT_WAIT(21600)) s(.SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_DQML(dl), .SDRAM_DQMH(dh), .SDRAM_BA(sba), .SDRAM_nCS(cs), .SDRAM_nWE(we),
	.SDRAM_nRAS(ras), .SDRAM_nCAS(cas), .SDRAM_CLK(), .SDRAM_CKE(), .init(init), .clk(clk_ram), .clk_ph(clk_ph), .quiesce(1'b0), .parked(),
	.addr0(cart_wr_addr[23:0]), .wrl0(1'b1), .wrh0(1'b1), .din0({cart_dl_data[7:0], cart_wr_addr0 ? cart_dl_data[7:0] : cart_dl_data[15:8]}),
	.dout0(), .req0(rom_wr), .ack0(rom_wrack), .addr1(24'd0), .wrl1(1'b0), .wrh1(1'b0), .din1(16'd0), .dout1(), .req1(1'b0), .ack1(),
	.addr2(24'd0), .wrl2(1'b0), .wrh2(1'b0), .din2(16'd0), .dout2(), .req2(1'b0), .ack2());
wire [12:0] ca; wire [1:0] cb; wire cdl, cdh, ccs, cwe, cras, ccas;
assign #2300 {ca, cb, cdl, cdh, ccs, cwe, cras, ccas} = {sa, sba, dl, dh, cs, we, ras, cas};
assign #2300 dqc = s.dq_oe ? s.dq_o : 16'hzzzz;
md_sdram_model #(.CL(3)) m(.clk(clk_ph), .cs_n(ccs), .ras_n(cras), .cas_n(ccas), .we_n(cwe), .ba(cb), .a(ca), .dqm({cdh, cdl}), .dq(dqc));
assign dq = 16'hzzzz;
integer i, seed = SEED, bad = 0, t0 = 0, cyc = 0;
reg [15:0] w [0:16383]; reg [15:0] e, g; reg [15:0] we_hist = 0; reg [24:1] a;
always @(posedge clk) cyc = cyc + 1;
initial begin
	for (i = 0; i < N; i = i + 1) w[i] = $random(seed);
	#200000; if (!LAZY) wait (s.ready);          // LAZY: the file comes before the chip is ready
	@(posedge clk) cart_dl <= 1; repeat (20) @(posedge clk); t0 = cyc;
	for (i = 0; i < N; i = i + 1) begin
		cart_dl_data <= w[i]; cart_dl_wr <= 1; @(posedge clk); cart_dl_wr <= 0;
		repeat (GAP - 3) @(posedge clk);
		while (cart_dl_wait) @(posedge clk);
		@(posedge clk); @(posedge clk);
	end
	t0 = cyc - t0; repeat (100) @(posedge clk);
	for (i = 0; i < (MS ? 2 * N : N); i = i + 1) begin
		a = i; g = m.mem[m.fold(a[24:23], a[13:1], a[22:14])];
		// a Z80 bus: the low byte is the one read (the high one is the file word's low byte on the DE10 too)
		e = MS ? {w[i / 2][7:0], (i & 1) ? w[i / 2][15:8] : w[i / 2][7:0]} : {w[i][7:0], w[i][15:8]};
		if (g !== e) begin bad = bad + 1; if (bad < 4) $display("FAIL word %0d: %h, want %h", i, g, e); end
	end
	$display("GAP %0d MS %0d LAZY %0d: %0d words in %0d clk_sys (%0d MB/s), rom_sz %0d, %0d wrong, %0d chip errors", GAP, MS, LAZY, N, t0,
		N * 2 * 537 / t0 / 10, rom_sz, bad, m.errors);
	if (!bad && !m.errors && rom_sz == (MS ? 2 * N : N)) $display("PASS"); else $display("FAILED");
	$finish;
end
initial begin #(64'd4_000_000_000); $display("FAILED timeout"); $finish; end
endmodule
SV
fail=0
one() { run "iverilog -g2012 -I $out -s tb -o $out/a.vvp $1 $out/tb.sv ${2:-de25/rtl/sdram_a5.sv} tb/de25/md_sdram_model.sv sys/de25/de25_sdram_clk.sv && vvp -n $out/a.vvp" > "$out/log" 2>&1 || :; grep -v finish "$out/log"; grep -q '^PASS' "$out/log"; }
for g in 4 6; do for ms in 0 1; do for l in 0 1; do one "-P tb.GAP=$g -P tb.MS=$ms -P tb.LAZY=$l" || fail=1; done; done; done
# the control: without its wait the block must lose words
sed -i 's/cart_dl_wait <= 1;/cart_dl_wait <= 0;/' "$out/dl.vh"
if one "-P tb.GAP=4 -P tb.MS=1" > /dev/null; then echo "FAIL fault no_wait: not caught"; fail=1; else echo "ok   fault no_wait: $(grep -m1 '^FAIL' "$out/log")"; fi
[ $fail = 0 ] && echo "PASSED: md_fio" || { echo "FAILED: md_fio"; exit 1; }
