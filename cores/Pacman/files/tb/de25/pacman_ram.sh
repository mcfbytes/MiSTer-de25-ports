#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's changed RAMs beside the DE10's (pacman_ram_tb.sv), and planted faults that must be seen.
# usage: tb/de25/pacman_ram.sh   (Verilator 5)   env: DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/pacman_ram; mkdir -p "$O"; O=$(cd "$O" && pwd)
go() {   # NAME RAMFILE
	verilator --binary --timing -j 2 --x-initial 0 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module pacman_ram_tb --Mdir "$O/$1" -o sim \
		-DMISTER_DE25=1 tb/de25/pacman_models.sv de25/rtl/ram_a5.sv "$2" tb/de25/pacman_ram_tb.sv > "$O/$1.build" 2>&1 < /dev/null ||
		{ grep -A3 '%Error' "$O/$1.build" | head; echo "FAIL pacman_ram: $1 does not build"; exit 1; }
	"$O/$1/sim" > "$O/$1.log" 2>&1 < /dev/null || true
}
fail=0; n=0
go good de25/rtl/pacman_ram_a5.sv; grep '^PASS\|^FAIL' "$O/good.log" || true; grep -q '^PASS' "$O/good.log" || fail=1
while IFS='~' read -r name expr; do
	n=$((n + 1)); sed "$expr" de25/rtl/pacman_ram_a5.sv > "$O/f.sv"
	if cmp -s "$O/f.sv" de25/rtl/pacman_ram_a5.sv; then echo "FAIL fault $name: the edit matched nothing"; fail=1; continue; fi
	go f "$O/f.sv"
	if grep -q '^FAIL pacman_ram' "$O/f.log"; then echo "ok   fault $name: $(grep '^FAIL pacman_ram' "$O/f.log" | cut -d: -f2 | cut -c1-90)"; else echo "FAIL fault $name: not seen"; fail=1; fi
done <<'EOF2'
no_hold_b~s/assign q_b = took ? qb : held;/assign q_b = qb;/
gate_b~s/.wren_b(wren_b \& enable_b)/.wren_b(wren_b)/
read_enable~s/if (re) q <= mem\[ra\];/q <= mem[ra];/
no_own~s/assign q = own ? wd : rd;/assign q = rd;/
spe_enable~s/always @(posedge clock) if (enable) begin/always @(posedge clock) begin/
EOF2
[ $fail = 0 ] && echo "PASSED: pacman_ram, $n planted faults seen" || { echo "FAILED: pacman_ram"; exit 1; }
