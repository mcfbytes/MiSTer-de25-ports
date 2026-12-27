#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's own RAM and FIFO forms (tb/de25/c64_ram_tb.sv); then each planted fault must fail. Contents: c64_opl_mem.py.
# usage: tb/de25/c64_ram.sh   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/c64_ram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
M=de25/rtl/iecdrv_misc_a5.sv; T=de25/rtl/snes_fifo_a5.sv; O=de25/rtl/c64_opl_a5.sv
one() { # DRIVE TAPE OPL PARAMETERS
	a=; for x in $4; do a="$a -P c64_ram_tb.$x"; done
	run "iverilog -g2012 -DMISTER_DE25 -DMISTER_LW -s c64_ram_tb -o $out/v $a tb/de25/c64_ram_tb.sv de25/rtl/ram_a5.sv sys/lw_cdc.sv $1 $2 $3 && vvp -n $out/v" > "$out/log" 2>&1
	grep -q '^PASS' "$out/log"
}
fail=0
for x in "SEED=1" "SEED=2 T48=20370" "SEED=3 T48=31718"; do one $M $T $O "$x" || fail=1; grep -v 'finish\|warning' "$out/log" | tail -8; done
one $M $T $O "" || { echo "FAIL base: the unfaulted design does not pass at the faults' setting"; fail=1; }
f=0
while IFS='|' read -r name file expr; do
	f=$((f + 1)); sed "$expr" "$file" > "$out/f.sv"
	if cmp -s "$file" "$out/f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	m=$M; t=$T; o=$O; case $file in "$M") m=$out/f.sv;; "$T") t=$out/f.sv;; *) o=$out/f.sv;; esac
	if one "$m" "$t" "$o" ""; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^BENCH' "$out/log"; then echo "ok   fault $name: $(grep -m1 '^BENCH' "$out/log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/log"; fail=1; fi
done <<'F'
no_forward|de25/rtl/iecdrv_misc_a5.sv|s/fwd ? fwd_d : rb/rb/
no_drop|de25/rtl/iecdrv_misc_a5.sv|s/wb_ok  = wb_d2 .*;/wb_ok  = wb_d2;/
tape_no_hold|de25/rtl/snes_fifo_a5.sv|s/else if (rdreq \& ~empty) q <= head;/else q <= head;/
opl_late_empty|de25/rtl/c64_opl_a5.sv|s/rbin_n == g2b(wg_r)/rbin == g2b(wg_r)/
F
[ $fail = 0 ] && echo "PASSED: c64_ram, 3 runs, $f planted faults caught" || { echo "FAILED: c64_ram"; exit 1; }
