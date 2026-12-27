#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/peripheral/sdram.sv with MISTER_DE25 against two strict chips (msx_sdram_tb.sv): the phase of de25/core_mhz at two sets
# of assumed board delays, each with the refresh counter in its four phases against clk_core, once more with a chip that has no tRAS lockout, then planted faults, which must each fail. `sweep` prints the phases that pass.
# usage: tb/de25/msx_sdram.sh [sweep | one PARAMETER=VALUE ...]   needs verilator 5 (--timing)   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
command -v verilator >/dev/null || { echo "msx_sdram.sh: needs verilator" >&2; exit 2; }
mkdir -p "${DE25_TB_OUT:-tb/out/de25}"
out=$(mktemp -d "${DE25_TB_OUT:-tb/out/de25}/msx_sdram.XXXXXX"); out=$(cd "$out" && pwd); trap 'rm -rf "$out"' EXIT
DUT=rtl/peripheral/sdram.sv
one() { # NAME DUT PARAMETERS
	a=; for x in $3; do a="$a -G$x"; done
	# shellcheck disable=SC2086
	verilator --binary --timing -j 2 -Wno-fatal -Wno-lint -Wno-style +define+MISTER_DE25 $a --top-module msx_sdram_tb -Mdir "$out/$1" \
		rtl/package.sv "$2" tb/de25/msx_sdram_model.sv tb/de25/msx_sdram_tb.sv > "$out/$1.log" 2>&1 || { echo "FAIL build" >> "$out/$1.log"; return 1; }
	for h in 0 1 2 3; do "$out/$1/Vmsx_sdram_tb" +ph=$h > "$out/$1.log.$h" 2>&1 & done; wait
	cat "$out/$1.log".[0-3] > "$out/$1.log"
	[ "$(grep -c '^PASS' "$out/$1.log")" = 4 ] && ! grep -q '^FAIL\|^CHIP' "$out/$1.log"
}
if [ "${1:-}" = one ]; then
	shift; r=0; one x $DUT "$*" || r=1; tail -30 "$out/x.log"; exit $r
fi
if [ "${1:-}" = sweep ]; then
	for d in "DC=2000 DI=1000" "DC=3300 DI=1500" "DC=4500 DI=2500"; do
		ok=
		for ph in 3000 4000 5000 6000 6747 7500 8500 9500 10500; do
			if one sw $DUT "P=$ph FILLS=40 NCPU=3000 $d"; then ok="$ok $ph"; fi
		done
		echo "$d: phases that pass:${ok:- none}"
	done
	exit 0
fi
P=$(grep -o '@[0-9]*ps' de25/core_mhz | tr -dc 0-9); fail=0
for d in "DC=2300 DI=1200" "DC=4500 DI=2000" "NO_TRAS_LOCKOUT=1"; do
	one r $DUT "P=$P $d" || fail=1
	grep '^PASS\|^FAIL\|^CHIP\|^tRAS\|%Error' "$out/r.log" | head -16
done
f=0
while IFS='|' read -r name expr; do
	f=$((f + 1)); sed "$expr" $DUT > "$out/f$f.sv"
	if cmp -s $DUT "$out/f$f.sv"; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	if one f "$out/f$f.sv" "P=$P"; then echo "FAIL fault $name: not caught"; fail=1
	elif grep -q 'FAIL build' "$out/f.log"; then echo "FAIL fault $name: did not build"; fail=1
	else echo "ok   fault $name: $(grep -m1 '^CHIP\|^FAIL' "$out/f.log")"; fi
done <<'F'
trfc_of_the_de10|s/state    <= STATE_IDLE_6;/state    <= STATE_IDLE_5;/
refresh_three_clocks_longer|s/STATE_IDLE_6: state <= STATE_IDLE_5;/STATE_IDLE_6: state <= 4'd12; 4'd12: state <= 4'd13; 4'd13: state <= 4'd14; 4'd14: state <= STATE_IDLE_5;/
trc_of_the_de10|s/state <= STATE_IDLE_3;      \/\/ tRC/state <= STATE_IDLE_2;      \/\/ tRC/
fill_byte_lost|/if (ch1_rq) memory_bus_ch1.sdram_ready <= 0;/d
startup_of_the_de10|s/sdram_startup_cycles= 15'd17600/sdram_startup_cycles= 15'd12100/
no_overdue_refresh|s/refresh_overdue     = 15'd640/refresh_overdue     = 15'd6400/
write_enable_late|s/dq_oe <= state == STATE_RW1/dq_oe <= state == STATE_IDLE_3/
data_not_held|s/if(dq_new) ch1_saved_data/ch1_saved_data/
data_one_clock_late|s/if(dq_new) ch1_saved_data <= dq_in/if(dq_new) ch1_saved_data <= SDRAM_DQ/
F
if [ $fail = 0 ]; then echo "PASSED: msx_sdram, 3 runs, $f planted faults caught"; else echo "FAILED: msx_sdram"; exit 1; fi
