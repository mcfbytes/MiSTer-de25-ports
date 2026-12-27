#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/sdram_de25.sv against a strict chip model (tb/de25/ep_sdram_tb.sv), behind Enterprise.sv's own reset, refresh gate and
# start-up copy. First upstream's controller at 64 MHz: it must fail, for tRCD and for a command to a precharging bank. Then the
# new one at 4, 8 and 16 MHz at the phase built (de25/core_mhz), and planted faults (ep_sdram_faults.txt) that must each fail.
# `sweep` prints the SDRAM clock phases that pass. It runs seven simulations at a time: about 4 minutes on 8 CPUs.
# usage: tb/de25/ep_sdram.sh [sweep]   env: DE25_TB_OUT; DE25_TB_IMAGE, an image with Icarus >= 12, if the host has none
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/ep_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
mkdir "$out/ok"; python3 -I tb/de25/ep_text.py "$out/ok"; cp de25/rtl/sdram_de25.sv "$out/ok/dut.sv"
one() { # DIRECTORY PARAMETERS: the controllers and the core's text come from DIRECTORY; the log goes there
	a=; for x in $2; do a="$a -P ep_sdram_tb.$x"; done
	run "iverilog -g2012 -I$1 -Irtl -s ep_sdram_tb -o $1/v $a tb/de25/ep_sdram_tb.sv tb/de25/ep_sdram_model.sv $1/dut.sv $1/sdram_up.v && vvp -n $1/v" > "$1/log" 2>&1
	grep -q '^PASS' "$1/log"
}
batch() { bn=$((${bn:-0} + 1)); [ $((bn % 7)) != 0 ] || wait; }   # seven simulations at a time
if [ "${1:-}" = sweep ]; then
	for d in "DC=1500 DI=1000" "DC=2300 DI=1200" "DC=3300 DI=1700" "DC=4500 DI=2000"; do
		for ph in 2000 2500 3000 3500 4000 4500 5208 5500 5885 6200 6500 7000 7500 8000 9000 10000; do
			w="$out/$(echo "$d" | tr -c 'A-Z0-9\n' _)$ph"; cp -r "$out/ok" "$w"
			{ one "$w" "SHORT=1 N=1000 P=$ph $d" && echo "$ph" > "$w/yes" || :; } & batch
		done; wait
		echo "$d: phases that pass: $(cat "$out/$(echo "$d" | tr -c 'A-Z0-9\n' _)"*/yes 2>/dev/null | sort -n | tr '\n' ' ')"
	done
	exit 0
fi
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0; n=0
if one "$out/ok" "UP=1 T=15624 P=7812 SHORT=1 N=1000"; then echo "FAIL upstream's controller passes the strict chip: the model does not see its faults"; fail=1
elif grep -q 'tRCD' "$out/ok/log" && grep -q 'precharging bank' "$out/ok/log"; then echo "ok   upstream's controller fails the strict chip: tRCD, and a command to a precharging bank"
else echo "FAIL upstream's controller fails for another reason, or did not build"; tail -5 "$out/ok/log"; fail=1; fi
# the design: the whole copy at 16 MHz, then the last 4 KB of it at every speed and with four sets of delays; the last two
# are the length and the speeds that the planted faults run with
while read -r par; do
	n=$((n + 1)); d="$out/r$n"; cp -r "$out/ok" "$d"; rm -f "$d/v" "$d/log"; one "$d" "P=$P SEED=$n $par" & batch
done <<EOF
SPEED=2
SPEED=2 SHORT=1 DC=1500 DI=1000
SPEED=2 SHORT=1 DC=3300 DI=1700
SPEED=2 SHORT=1 DC=4500 DI=2000
SPEED=1 SHORT=1
SPEED=0 SHORT=1
SPEED=2 SHORT=1 N=3000
SPEED=0 SHORT=1 N=3000
EOF
f=0
while IFS='|' read -r name what par expr; do
	f=$((f + 1)); d="$out/f$f"; cp -r "$out/ok" "$d"; rm -f "$d/v" "$d/log"
	case $what in dut) t=dut.sv;; *) t=glue.svh;; esac
	sed "$expr" "$out/ok/$t" > "$d/$t"
	if cmp -s "$out/ok/$t" "$d/$t"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; else one "$d" "P=$P SHORT=1 N=3000 $par" & batch; fi
done < tb/de25/ep_sdram_faults.txt
wait
k=0; while [ $k -lt $n ]; do
	k=$((k + 1)); grep -q '^PASS' "$out/r$k/log" || fail=1
	grep -v 'finish\|warning: Static' "$out/r$k/log" | tail -8
done
k=0
while IFS='|' read -r name what par expr; do
	k=$((k + 1)); l="$out/f$k/log"; [ -f "$l" ] || continue
	if grep -q '^PASS' "$l"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q '^CHIP\|^BENCH' "$l"; then echo "ok   fault $name: $(grep -m1 '^CHIP\|^BENCH' "$l")"
	else echo "FAIL fault $name: no finding"; tail -3 "$l"; fail=1; fi
done < tb/de25/ep_sdram_faults.txt
[ $fail = 0 ] && echo "PASSED: ep_sdram, $n runs, $f planted faults caught" || { echo "FAILED: ep_sdram"; exit 1; }
