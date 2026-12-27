#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram_burst.sv with MISTER_DE25 against a strict chip and against upstream's text (iigs_sdram_tb.sv), at two sets of
# assumed board delays, then planted faults, which must each fail. `sweep` prints the phases that pass.
# usage: tb/de25/iigs_sdram.sh [sweep]   needs verilator 5 (--timing), git   env: DE25_TB_OUT,
# DE25_TB_UPSTREAM (a directory with upstream's text at 7adecde, where there is no git history)
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "iigs_sdram.sh: needs verilator" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/iigs_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
up() { if [ -n "${DE25_TB_UPSTREAM:-}" ]; then cat "$DE25_TB_UPSTREAM/$1"; else git show "7adecde:$1"; fi; }
DUT=rtl/sdram_burst.sv
up rtl/sdram_burst.sv | sed 's/^module sdram_burst /module sdram_burst_ref /' > "$out/ref.sv"
grep -q '^module sdram_burst_ref' "$out/ref.sv" || { echo "FAIL iigs_sdram: no upstream text"; exit 1; }
one() { # NAME DUT PARAMETERS
	a=; for x in $3; do a="$a -G$x"; done
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style +define+MISTER_DE25 $a --top-module iigs_sdram_tb -Mdir "$out/$1" \
		"$2" "$out/ref.sv" sys/de25/de25_sdram_clk.sv vsim/sdram_tb/altddio_out.v tb/de25/iigs_sdram_model.sv tb/de25/iigs_sdram_tb.sv \
		> "$out/$1.log" 2>&1 || { echo "FAIL build" >> "$out/$1.log"; return 1; }
	"$out/$1/Viigs_sdram_tb" > "$out/$1.log" 2>&1 || return 1
	grep -q '^PASS' "$out/$1.log" && ! grep -q '^FAIL\|^CHIP' "$out/$1.log"
}
if [ "${1:-}" = sweep ]; then
	for d in "DC=0 DI=1200" "DC=500 DI=2000" "DC=0 DI=2500"; do
		ok=
		for ph in 1000 2000 3000 4000 5000 6000 7000 8000; do
			if one sw $DUT "P=$ph N=6000 $d"; then ok="$ok $ph"; fi
		done
		echo "$d: phases that pass:${ok:- none}"
	done
	exit 0
fi
NF=${NF:-12000}     # words per planted fault
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0
for d in "DC=0 DI=1200" "DC=0 DI=1200 N=$NF" "DC=0 DI=2500"; do
	one r $DUT "P=$P $d" || fail=1
	grep '^PASS\|^FAIL\|^CHIP\|%Error' "$out/r.log" | head -12
done
f=0; [ $fail = 0 ] || { echo "FAILED: iigs_sdram, no fault planted"; exit 1; }
while IFS='|' read -r name want expr; do     # a fault counts only by the message it must cause
	f=$((f + 1)); sed "$expr" $DUT > "$out/f$f.sv"
	if cmp -s $DUT "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one f "$out/f$f.sv" "P=$P N=$NF" < /dev/null; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q 'FAIL build' "$out/f.log"; then echo "FAIL fault $name: did not build"; fail=1
	elif l=$(grep -m1 "^\(CHIP\|FAIL\) $want" "$out/f.log"); then echo "ok   fault $name: $l"
	else echo "FAIL fault $name: other messages: $(grep -m3 '^CHIP\|^FAIL' "$out/f.log" | tr '\n' ' ')"; fail=1; fi
done <<'F'
trfc_of_the_de10|tRFC to ACTIVE|s/if (after_rfs && (ack0/if (1'b0 \&\& (ack0/
round_not_shortened|a round does not end|s/late <= after_rfs;/late <= 1'b0;/
no_start_up_refresh|mode register before|s/? CMD_AUTO_REFRESH : CMD_NOP;/? CMD_NOP : CMD_NOP;/
ready_too_early|ready before the chip|s/ready <= (mode == MODE_NORMAL)/ready <= 1'b1/
no_power_up_wait|PRECHARGE inside|s/pwr_wait = ~&pwr_cnt/pwr_wait = 1'b0/
write_not_driven|ch3 word|s/<= CMD_WRITE; dq_oe <= 1'b1/<= CMD_WRITE; dq_oe <= 1'b0/
native_word_one_early|ch3 word|s/serving == 2'd3 \&\& state == STATE_LDAT0/serving == 2'd3 \&\& state == STATE_RDAT0/
F
if [ $fail = 0 ]; then echo "PASSED: iigs_sdram, 3 runs, $f planted faults caught"; else echo "FAILED: iigs_sdram"; exit 1; fi
