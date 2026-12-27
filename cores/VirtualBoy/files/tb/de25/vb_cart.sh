#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The cartridge path in the DE25 build: vb_cart_rom, vb_cart_sdram, sdram_a5 and a strict chip model (vb_cart_tb.sv). No
# ROM word lost while the cartridge RAM is filled, the download not held up by the fill, and every CPU read answered by
# the clock the CPU takes it. Then five planted faults must fail; the first is upstream's own text, which has no place to
# hold a word that meets a busy port, the second a wait that is high whenever the port is busy.
# usage: tb/de25/vb_cart.sh   needs iverilog 12; env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/vb_cart; mkdir -p "$O"
command -v iverilog >/dev/null || { echo "vb_cart.sh: needs iverilog" >&2; exit 2; }
ROM=rtl/Mem/vb_cart_rom.sv
run() {   # NAME MACRO CONTROLLER PARAMS...
	n=$1 m=$2 c=$3; shift 3; P=
	for p in "$@"; do P="$P -Pvb_cart_tb.$p"; done
	# shellcheck disable=SC2086
	iverilog -g2012 -DSYNTHESIS $m $P -s vb_cart_tb -o "$O/$n.vvp" tb/de25/vb_cart_tb.sv tb/de25/vb_sdram_model.sv "$ROM" \
		rtl/Mem/vb_cart_sdram.sv "$c" sys/de25/de25_sdram_clk.sv > "$O/$n.err" 2>&1 || { cat "$O/$n.err"; echo "FAIL vb_cart: $n does not compile"; exit 1; }
	timeout 900 vvp -n "$O/$n.vvp" > "$O/$n.log" 2>&1 || true
}
fail=0
for a in "s1 SEED=1" "s2 SEED=2" "large FILL=60000" "steady STEADY=1"; do
	# shellcheck disable=SC2086
	set -- $a
	run "$1" -DMISTER_DE25 de25/rtl/sdram_a5.sv "$2"
	grep -v 'finish called' "$O/$1.log"; grep -q '^PASS' "$O/$1.log" || fail=1
done
expect() { if ! grep -q '^FAIL: [0-9]' "$O/$1.log"; then echo "FAIL fault $1 ($2) was not seen"; fail=1; else echo "ok   fault $1 ($2) fails: $(grep -m1 "^FAIL" "$O/$1.log" | cut -c7-90)"; fi; }
sed 's/(!old_rom_download_q || load_pending_q));/(!old_rom_download_q || load_pending_q || !storage_write_ready_w));/' "$ROM" > "$O/stall.sv"
cmp -s "$ROM" "$O/stall.sv" && fail=1
ROM=$O/stall.sv; run stall -DMISTER_DE25 de25/rtl/sdram_a5.sv STEADY=1; ROM=rtl/Mem/vb_cart_rom.sv
grep -q 'stood still' "$O/stall.log" || fail=1
expect stall "ioctl_wait high while the port is busy"
run hold "" de25/rtl/sdram_a5.sv; expect hold "upstream's text: no hold register"
sed "s/W_CAS      = 5'd3/W_CAS      = 5'd4/" de25/rtl/sdram_a5.sv > "$O/late.sv"; cmp -s de25/rtl/sdram_a5.sv "$O/late.sv" && fail=1
run late -DMISTER_DE25 "$O/late.sv"; expect late "read data a clock later"
sed "s/W_RCD      = 5'd1/W_RCD      = 5'd2/" de25/rtl/sdram_a5.sv > "$O/rcd.sv"; cmp -s de25/rtl/sdram_a5.sv "$O/rcd.sv" && fail=1
run rcd -DMISTER_DE25 "$O/rcd.sv"; expect rcd "READ a clock later"
sed "s/refresh_debt_q != 3'd7/refresh_debt_q == 3'd0/" de25/rtl/sdram_a5.sv > "$O/debt.sv"; cmp -s de25/rtl/sdram_a5.sv "$O/debt.sv" && fail=1
run debt -DMISTER_DE25 "$O/debt.sv"; grep -q 'refreshes were lost' "$O/debt.log" || fail=1
expect debt "two of three refresh pulses forgotten"
[ $fail = 0 ] && echo "PASSED: vb_cart" || { echo "FAILED: vb_cart"; exit 1; }
