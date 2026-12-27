#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The SDRAM controller's DE25 copy and upstream's file in lock step, each on a chip model, the copy's a strict one
# (tb/de25/pc88_sdram_tb.vhd). Upstream's file, held to the strict model, must fail; so must each planted fault.
# usage: tb/de25/pc88_sdram.sh [sweep]   env: DE25_TB_OUT; needs GHDL >= 4 on PATH, about 1 GB
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null || { echo "pc88_sdram.sh: needs ghdl on PATH" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/pc88_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
F="--std=08 -fsynopsys -frelaxed -fexplicit -Wno-hide -Wno-shared"
build() { # DIRECTORY REFERENCE COPY: the two controllers, their 50 ms start-up cut to 2 us
	mkdir -p "$1"
	for x in ref dut; do
		[ $x = ref ] && s=$2 || s=$3
		tr -d '\r' < "$s" | LC_ALL=C tr -cd '\11\12\40-\176' | sed 's/^\(constant clockwtime[^=]*:=\)50000;/\12;/' > "$1/$x.vhd"
		grep -q '^constant clockwtime.*:=2;' "$1/$x.vhd" || { echo "FAIL pc88_sdram: no clockwtime in $s"; exit 1; }
	done
	sed -i 's/SDRAMCde0cvDEMU2/upstream_sdram/g' "$1/ref.vhd"
	for f in rtl/addressmap_MiSTer_pkg.vhd "$1/ref.vhd" "$1/dut.vhd" tb/de25/pc88_sdram_model.vhd tb/de25/pc88_sdram_tb.vhd; do
		ghdl -a $F --workdir="$1" "$f" >> "$1/log" 2>&1 || { tail -5 "$1/log"; echo "FAIL pc88_sdram: $f"; exit 1; }
	done
	(cd "$1" && ghdl -e $F --workdir="$1" pc88_sdram_tb) >> "$1/log" 2>&1 || { tail -5 "$1/log"; exit 1; }
}
run() { # DIRECTORY GENERICS: true when it passes
	w=$1; shift; g=; for x in "$@"; do g="$g -g$x"; done
	(cd "$w" && ghdl -r $F --workdir="$w" pc88_sdram_tb $g --ieee-asserts=disable-at-0) > "$w/run" 2>&1 || :
	grep -q 'PASS$' "$w/run"
}
R=rtl/sdramcde0cvDEMU2.vhd; C=de25/rtl/sdramcde0cvDEMU2_a5.vhd; fail=0
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9)
build "$out/ok" $R $C
if [ "${1:-}" = sweep ]; then
	for d in "D_OUT=1500 D_IN=1500" "D_OUT=2500 D_IN=2500" "D_OUT=3500 D_IN=3500"; do
		ok=; for ph in 3400 5000 5700 6588 7529 $P 9529 10471 11400 12000 12700; do run "$out/ok" PHASE=$ph CYCLES=60000 $d && ok="$ok $ph" || :; done
		echo "$d: phases that pass:${ok:- none}"
		case "$ok " in *" $P "*) ;; *) echo "FAIL the build's own phase, $P ps, does not pass"; fail=1;; esac
		case "$ok " in *" 12700 "*) echo "FAIL 12700 ps passes: the pins are held 0.5 ns, the chip needs 1"; fail=1;; esac
	done
	[ $fail = 0 ] && echo "PASSED: pc88_sdram sweep" || echo "FAILED: pc88_sdram sweep"
	exit $fail
fi
for a in "SEED=1" "SEED=2 FAST=1" "SEED=3 CYCLES=2000000" "SEED=4 FAST=1 CYCLES=2000000"; do
	if run "$out/ok" PHASE="$P" $a; then echo "ok   $a: $(grep -o 'accesses.*' "$out/ok/run")"
	else fail=1; echo "FAIL $a"; grep -v 'accesses' "$out/ok/run" | head -8; fi
done
build "$out/up" $R $R
# upstream against itself: no difference, and the strict model must name each of upstream's three broken times
run "$out/up" PHASE=6588 CYCLES=200000 SAME=1 SHOW=1000000 || :
miss=; for x in 'copy: tRAS' 'copy: tWR' 'copy: tRFC' 'FAIL: 0 differences'; do grep -q "$x" "$out/up/run" || miss="$miss '$x'"; done
if [ -n "$miss" ]; then echo "FAIL upstream's controller on the strict model: not in the log:$miss"; tail -3 "$out/up/run"; fail=1
else echo "ok   upstream's controller breaks: $(grep -o 'copy: t[A-Z]*' "$out/up/run" | sort -u | tr '\n' ' ')"; fi
# above the window's upper edge (12.176 ns): both hold checks must speak
run "$out/ok" PHASE=12700 CYCLES=60000 SHOW=1000000 || :
miss=; for x in 'copy: command hold' 'copy: data hold' 'FAIL: '; do grep -q "$x" "$out/ok/run" || miss="$miss '$x'"; done
if [ -n "$miss" ]; then echo "FAIL 12700 ps: not in the log:$miss"; fail=1; else echo "ok   12700 ps breaks the hold time"; fi
while IFS='|' read -r name expr; do
	mkdir -p "$out/f"; sed "$expr" $C > "$out/f.vhd"
	! cmp -s $C "$out/f.vhd" || { echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; }
	rm -rf "$out/f"; build "$out/f" $R "$out/f.vhd"
	if run "$out/f" PHASE="$P" CYCLES=100000; then echo "FAIL fault $name: not caught"; fail=1
	else echo "ok   fault $name: $(grep -m1 -o 'copy: .*\|[A-Za-z ]* differs' "$out/f/run" || echo stopped)"; fi
done <<'EOF'
no late window|s/^\(\t*VIDLATE\t\t<=\)'1';/\1'0';/
precharge a clock late|s/^\t\t\t\twhen 4 =>/\t\t\t\twhen 5 =>/
capture past the word|s/dq_i<=PMEMDAT;/dq_i<=PMEMDAT after 14 ns;/
no late capture|s/^\(\t*\)VIDW2<='1';/\1VIDW2<='0';/
EOF
[ $fail = 0 ] && echo "PASSED: pc88_sdram" || { echo "FAILED: pc88_sdram"; exit 1; }
