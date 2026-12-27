#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's RAM forms for Agilex 5 (tb/de25/ql_ram_tb.sv), three planted faults, and the two ROM files against upstream's.
# usage: tb/de25/ql_ram.sh   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
python3 -I de25/tools/ql_mif.py --check
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/ql_ram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
one() { # DPRAM ROM
	run "iverilog -g2012 -s ql_ram_tb -o $out/v tb/de25/ql_ram_tb.sv tb/de25/ql_syncram.sv de25/rtl/ram_a5.sv $1 $2 && vvp -n $out/v" > "$out/log" 2>&1
	grep -q '^PASS' "$out/log"
}
R=de25/rtl/dpram_a5.sv; M=de25/rtl/mgc_rom_a5.sv; fail=0
one $R $M || fail=1; grep '^PASS\|^FAIL\|rror' "$out/log" || :
sed 's/wren & byteena_a\[n\]/wren/' $R > "$out/no_byte_enable.sv"
sed 's/data\[n\*8 +: 8\]/data[(1-n)*8 +: 8]/' $R > "$out/bytes_swapped.sv"
sed 's/^always @(posedge clock) q <= rom_q;/always @* q = rom_q;/' $M > "$out/rom_one_clock.sv"
for f in no_byte_enable bytes_swapped rom_one_clock; do
	case $f in rom*) set -- $R "$out/$f.sv"; o=$M;; *) set -- "$out/$f.sv" $M; o=$R;; esac
	if cmp -s "$out/$f.sv" $o; then echo "FAIL fault $f: the edit matched nothing"; fail=1
	elif one "$1" "$2" || ! grep -q '^FAIL' "$out/log"; then echo "FAIL fault $f: not caught, or did not run"; fail=1
	else echo "ok   fault $f caught"; fi
done
[ $fail = 0 ] && echo "PASSED: ql_ram" || { echo "FAILED: ql_ram"; exit 1; }
