#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's own DE25 RAMs (tb/de25/sms_ram_tb.sv) against their DE10 forms, with planted faults. An array read that
# no_rw_check leaves undefined is X here (SMS_A5_RDW_X).
# usage: tb/de25/sms_ram.sh   env: DE25_TB_OUT, DE25_TB_IMAGE (default de25-tb-iv:local)
set -eu
cd "$(dirname "$0")/../.."
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/sms_ram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm --cpus 1 --memory 6g -u "$(id -u):$(id -g)" -v "$PWD:$PWD" -v "$out:$out" -w "$PWD" "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
one() { # TOP FILES
	run "iverilog -g2012 -DMISTER_DE25=1 -DSMS_A5_RDW_X=1 -s $1 -o $out/t.vvp $2 && vvp -n $out/t.vvp" > "$out/log" 2>&1
	grep -q '^PASS' "$out/log"
}
R=de25/rtl/sms_ram_a5.sv; fail=0; f=0
one sms_ram_tb "tb/de25/sms_ram_tb.sv $R" || fail=1; echo "ram:    $(grep -m3 'PASS\|FAIL\|error\|wanted' "$out/log")"
while IFS='|' read -r name file expr; do
	f=$((f + 1)); sed "$expr" "$file" > "$out/f.sv"
	if cmp -s "$file" "$out/f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	set -- sms_ram_tb "tb/de25/sms_ram_tb.sv $out/f.sv"
	if one "$1" "$2"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep '^FAIL' "$out/log" | grep -qv 'FAIL 0 wrong'; then echo "ok   fault $name: $(grep -m1 '^FAIL' "$out/log")"; else echo "FAIL fault $name: did not run"; tail -3 "$out/log"; fail=1; fi
done <<'F'
no_forward|de25/rtl/sms_ram_a5.sv|s/assign q = new_q ? d_q : q_raw/assign q = q_raw/
old_is_new|de25/rtl/sms_ram_a5.sv|s/if (pa_lands) mem\[pa_addr\] <= pa_d/if (we_a) mem[addr_a] <= d_a/
no_b_forward|de25/rtl/sms_ram_a5.sv|s/else if (pa_we \&\& pa_addr == addr_b)     fb <= pa_d;//
fill_zero|de25/rtl/sms_ram_a5.sv|s/mem\[i\] = FILL/mem[i] = 0/
F
[ $fail = 0 ] && echo "PASSED: sms_ram, $f planted faults caught" || { echo "FAILED: sms_ram"; exit 1; }
