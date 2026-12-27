#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Dave, the floppy controller and the block RAM forms of the DE25 build (tb/de25/ep_unit_tb.sv), the first two in step with the
# DE10's text of the same file; then planted faults that must each fail.
# usage: tb/de25/ep_unit.sh   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/ep_unit.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
mkdir "$out/ok"; python3 -I tb/de25/ep_text.py "$out/ok"; cp de25/rtl/ep_ram_a5.sv "$out/ok/ram.sv"
one() { # TOP DIRECTORY SEED
	p=; [ "$1" = ep_ram_tb ] || p="-P $1.SEED=$3"
	run "iverilog -g2012 -s $1 $p -o $2/v tb/de25/ep_unit_tb.sv tb/de25/ep_syncram.sv de25/rtl/ram_a5.sv $2/ram.sv $2/audio_new.v $2/audio_up.v $2/wd17xx_new.v $2/wd17xx_up.v && vvp -n $2/v" > "$2/log" 2>&1
	grep -q '^PASS' "$2/log"
}
fail=0
for t in ep_audio_tb.1 ep_audio_tb.2 ep_audio_tb.3 ep_fdd_tb.1 ep_fdd_tb.2 ep_fdd_tb.3 ep_ram_tb.1; do
	cp -r "$out/ok" "$out/$t"; one "${t%.*}" "$out/$t" "${t#*.}" &
done
wait
for t in ep_audio_tb.1 ep_audio_tb.2 ep_audio_tb.3 ep_fdd_tb.1 ep_fdd_tb.2 ep_fdd_tb.3 ep_ram_tb.1; do
	grep -q '^PASS' "$out/$t/log" || fail=1
	grep '^PASS\|^FAIL\|BENCH\|rror' "$out/$t/log" || { echo "FAIL $t: no verdict"; tail -3 "$out/$t/log"; }
done
f=0
while IFS='|' read -r name top file expr; do
	f=$((f + 1)); d="$out/f$f"; cp -r "$out/ok" "$d"
	sed "$expr" "$out/ok/$file" > "$d/$file"
	if cmp -s "$out/ok/$file" "$d/$file"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; else one "$top" "$d" 1 & fi
done < tb/de25/ep_unit_faults.txt
wait; f=0
while IFS='|' read -r name top file expr; do
	f=$((f + 1)); l="$out/f$f/log"; [ -f "$l" ] || continue
	if grep -q '^PASS' "$l"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^FAIL' "$l"; then echo "ok   fault $name: $(grep -m1 '^FAIL' "$l")"
	else echo "FAIL fault $name: did not run"; tail -3 "$l"; fail=1; fi
done < tb/de25/ep_unit_faults.txt
[ $fail = 0 ] && echo "PASSED: ep_unit, $f planted faults caught" || { echo "FAILED: ep_unit"; exit 1; }
