#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The main memory (rtl/dpram.sv) as the DE25 build reads it gives upstream's bytes to the picture and to the CPU, also when
# both meet at one address (tb/de25/pcw_vram_tb.sv). Planted faults must each fail.
# usage: tb/de25/pcw_vram.sh   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/pcw_vram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
S=rtl/dpram.sv
{ echo '`undef MISTER_DE25'; sed 's/^module dpram /module dpram_up /' $S; } > "$out/up.sv"
one() { # NAME: its text is NAME.sv
	{ echo '`define MISTER_DE25'; cat "$out/$1.sv"; } > "$out/$1.d.sv"
	run "iverilog -g2012 -s pcw_vram_tb -o $out/$1.v $out/$1.d.sv $out/up.sv tb/de25/pcw_ram_model.sv tb/de25/pcw_vram_tb.sv && vvp -n $out/$1.v" > "$out/$1.log" 2>&1
	grep -q '^PASS' "$out/$1.log"
}
fail=0; f=0
cp $S "$out/ok.sv"; one ok || fail=1
grep -v finish "$out/ok.log" | tail -8
# with a failing unmodified run every fault would look caught
[ $fail = 0 ] || { echo "FAILED: pcw_vram, before any planted fault"; exit 1; }
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" $S > "$out/f$f.sv"
	if cmp -s $S "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one "f$f"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$out/f$f.log"; then echo "ok   fault $name: $(grep -m1 '^BENCH' "$out/f$f.log")"
	else echo "FAIL fault $name: did not run"; tail -3 "$out/f$f.log"; fail=1; fi
done <<'F'
no_hold|s/hit_d ? held : qa/qa/
two_writes_in_a_row|s/hit_d ? din_d : a_dout/a_dout/
new_byte_shown|s/held <= hit_d ? din_d : a_dout/held <= b_din/
F
[ $fail = 0 ] && echo "PASSED: pcw_vram, $f planted faults caught" || { echo "FAILED: pcw_vram"; exit 1; }
