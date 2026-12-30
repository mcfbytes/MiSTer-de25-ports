#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's changed RAMs beside the DE10's (galaga_ram_tb.sv), and planted faults that must be seen.
# usage: tb/de25/galaga_ram.sh   (Verilator 5)   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/galaga_ram; mkdir -p "$O"; O=$(cd "$O" && pwd)
go() {   # NAME RAMFILE
	verilator --binary --timing -j 2 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module galaga_ram_tb --Mdir "$O/$1" -o sim \
		-DMISTER_DE25=1 tb/de25/galaga_models.sv de25/rtl/ram_a5.sv "$2" tb/de25/galaga_ram_tb.sv > "$O/$1.build" 2>&1 < /dev/null ||
		{ grep -A3 '%Error' "$O/$1.build" | head; echo "FAIL galaga_ram: $1 does not build"; exit 1; }
	"$O/$1/sim" > "$O/$1.log" 2>&1 < /dev/null || true
}
fail=0; n=0
go good de25/rtl/galaga_ram_a5.sv; grep '^PASS\|^FAIL' "$O/good.log" || true; grep -q '^PASS' "$O/good.log" || fail=1
while IFS='~' read -r name expr; do
	n=$((n + 1)); sed "$expr" de25/rtl/galaga_ram_a5.sv > "$O/f.sv"
	if cmp -s "$O/f.sv" de25/rtl/galaga_ram_a5.sv; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	go f "$O/f.sv"
	if grep -q '^FAIL galaga_ram' "$O/f.log"; then echo "ok   fault $name: $(grep '^FAIL galaga_ram' "$O/f.log" | cut -d: -f2 | cut -c1-90)"; else echo "FAIL fault $name: not seen"; fail=1; fi
done <<'EOF2'
both_write~s/wire we_b = we_r \& ~(wren_a \& same);/wire we_b = we_r;/
no_forward_a~s/assign q_a = fwd_a ? fwd_d : qa;/assign q_a = qa;/
no_own_b~s/assign q_b = own_b ? fwd_d : /assign q_b = /
no_hold_b~s/hold_b ? last_b : qb;/qb;/
port_b_direct~s/.address_b(ad_r), .data_b(d_r), .wren_b(we_b)/.address_b(address_b), .data_b(data_b), .wren_b(wren_b)/
EOF2
[ $fail = 0 ] && echo "PASSED: galaga_ram, $n planted faults seen" || { echo "FAILED: galaga_ram"; exit 1; }
