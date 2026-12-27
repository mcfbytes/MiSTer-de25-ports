#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv as the DE25-Nano builds it, against a strict chip model and clock by clock beside upstream's text
# (tb/de25/adam_sdram_tb.sv): a download at every lane gap from 4 to 7, Z80-shaped traffic on both channels, two spreads
# of assumed board delays at the phase built (de25/core_mhz). `sweep` prints the working phases; planted faults must each fail.
# usage: tb/de25/adam_sdram.sh [sweep]   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local), ADAM_BASE (a674b35), ADAM_BASEDIR (a directory with upstream's text)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/adam_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
up() { if [ -n "${ADAM_BASEDIR:-}" ]; then cat "$ADAM_BASEDIR/$1"; else git show "${ADAM_BASE:-a674b35}:$1"; fi; }
up rtl/sdram.sv | sed 's/^module sdram$/module sdram_de10/' > "$out/de10.sv"
grep -q '^module sdram_de10$' "$out/de10.sv" || { echo "FAILED: adam_sdram, upstream's module was not found"; exit 1; }
# the DE25's text with the macro resolved, so that a planted fault edits what is built
python3 -I - "$out/dut.sv" <<'EOP'
import re, sys
live, st = [], []
for l in open('rtl/sdram.sv'):
    m = re.match(r'`(ifdef|ifndef|else|endif)\b\s*(\w*)', l)
    if not m:
        if all(st): live.append(l)
    elif m.group(1) == 'endif': st.pop()
    elif m.group(1) == 'else': st[-1] = not st[-1]
    else:
        assert m.group(2) == 'MISTER_DE25'
        st.append(m.group(1) == 'ifdef')
open(sys.argv[1], 'w').write(''.join(live))
EOP
DUT=$out/dut.sv
one() { # NAME DUT PARAMETERS
	a=; for x in $3; do a="$a -P adam_sdram_tb.$x"; done
	run "iverilog -g2012 -s adam_sdram_tb -o $out/$1.vvp $a tb/de25/adam_sdram_tb.sv tb/de25/adam_sdram_model.sv $out/de10.sv $2 && vvp -n $out/$1.vvp" > "$out/$1.log" 2>&1
	grep -q '^PASS' "$out/$1.log"
}
if [ "${1:-}" = sweep ]; then
	for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		ok=
		for ph in 8000 10000 11719 13000 14000 15000 15500 16000 17000 18000 19000 19400 20000 21000 22000 23000; do
			one sw "$DUT" "P=$ph N=300 NDL=300 $d" && ok="$ok $ph" || :
		done
		echo "$d: phases that pass:${ok:- none}"
	done
	exit 0
fi
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0; n=0
for g in 4 5 6 7; do for d in "DC=2300 DI=1200" "DC=4500 DI=2000"; do
	n=$((n + 1))
	one r "$DUT" "P=$P GAP=$g SEED=$n $d" || fail=1
	grep -v "finish\|warning: Static" "$out/r.log" | tail -8
done; done
# the wait is needed: without it the same download must lose bytes
if one w "$DUT" "P=$P NOWAIT=1"; then echo "FAIL control: a download without ioctl_wait passed"; fail=1
else echo "ok   control, no ioctl_wait: $(grep -m1 'wrote\|^FAIL' "$out/w.log")"; fi
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" "$DUT" > "$out/f$f.sv"
	if cmp -s "$DUT" "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one f "$out/f$f.sv" "P=$P N=3000 NDL=1500"; then echo "FAIL fault $name: not caught"; fail=1
	else grep -q '^FAIL\|CHIP' "$out/f.log" && echo "ok   fault $name: $(grep -m1 'CHIP\|READ\|APART\|wrote\|^FAIL' "$out/f.log")" || { echo "FAIL fault $name: did not run"; tail -3 "$out/f.log"; fail=1; }; fi
done <<'F'
two_refreshes_at_start|s/11'd17, 11'd16, 11'd15, 11'd14, 11'd13, 11'd12, 11'd11, 11'd10:/11'd15, 11'd10:/
no_precharge_all|s/11'd20:  boot_cmd = CMD_PRECHARGE/11'd20:  boot_cmd = CMD_NOP/
no_boot_wait|s/11'h7FF/11'd40/
one_more_clock_in_the_slot|s/CAS_LATENCY + 3'd2;/CAS_LATENCY + 3'd3;/
capture_early|s/CAS_LATENCY + 3'd2;/CAS_LATENCY + 3'd1;/
slow_refresh|s/REFRESH_PERIOD = 11'd333/REFRESH_PERIOD = 11'd780/
no_auto_precharge|s/{dqm, 2'b10, /{dqm, 2'b00, /
wrong_byte_mask|s/{we \& ~a\[0\], we \& a\[0\]}/{we \& a[0], we \& ~a[0]}/
stale_write_data|s/dq_out  <= {wdata, wdata};/dq_out  <= {ch0_din, ch0_din};/
write_enable_late|s/dq_oe   <= 1'b0;/dq_oe   <= (state == STATE_CONT + 3'd1) \&\& we \&\& ram_req;/;s/^            dq_oe  <= 1'b1;//
cached_word_kept_on_write|s/last_ok\[0\] <= 1'b0;                 .*//
F
if [ $fail = 0 ]; then echo "PASSED: adam_sdram, $n runs, $f planted faults caught"; else echo "FAILED: adam_sdram"; exit 1; fi
