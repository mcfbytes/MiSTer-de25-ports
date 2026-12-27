#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The flattened sm510 beside the DE10's, clock by clock (gnw_sm510_tb.sv), and a planted fault that must show.
# usage: tb/de25/gnw_sm510.sh [CLOCKS]   (needs verilator >= 5, python3)   env: GNW_CPU=N, that cpu_id only, with its own programs
set -eu
cd "$(dirname "$0")/../.."
python3 -B de25/tools/flat_sm510.py --check
O=${DE25_TB_OUT:-tb/out/de25}/gnw_sm510; mkdir -p "$O"; O=$(cd "$O" && pwd)
sed 's/^module sm510 (/module sm510_de10 (/' rtl/sm510.sv > "$O/sm510_de10.sv"
grep -q '^module sm510_de10' "$O/sm510_de10.sv" || { echo "FAIL gnw_sm510: rtl/sm510.sv has another head"; exit 1; }
go() {
	rm -rf "${O:?}/${1:?}"
	verilator --binary --timing -j 4 -O3 -CFLAGS -O2 -Wno-fatal -Wno-lint -Wno-style --x-initial 0 --top-module gnw_sm510_tb --Mdir "$O/$1" -o sim \
		tb/de25/gnw_sm510_tb.sv rtl/cpu/instructions.sv "$O/sm510_de10.sv" "$2" rtl/cpu/divider.sv rtl/ram.sv \
		> "$O/$1.log" 2>&1 || { tail -5 "$O/$1.log"; echo "FAIL gnw_sm510: $1 does not build"; exit 1; }
	"$O/$1/sim" "+n=${3:-400000}" ${GNW_CPU:++cpu=$GNW_CPU +verilator+seed+$((GNW_CPU + 1))} > "$O/$1.out" 2>&1 || true
}
go flat de25/rtl/sm510_flat.sv "${1:-400000}"
grep 'cpu_id\|^FAIL' "$O/flat.out"; grep -q '^PASS' "$O/flat.out" || { echo "FAILED gnw_sm510"; exit 1; }
sed "s/inst_Acc <= ~inst_Acc;/inst_Acc <= inst_Acc;/" de25/rtl/sm510_flat.sv > "$O/fault.sv"
cmp -s de25/rtl/sm510_flat.sv "$O/fault.sv" && { echo "FAIL gnw_sm510: the planted fault changes nothing"; exit 1; }
go fault "$O/fault.sv" 40000
# a real difference, not the coverage limits, which so short a run misses with or without the fault
grep -q '^FAIL cpu .* pc ' "$O/fault.out" || { echo "FAILED gnw_sm510: a COMA that does nothing was not seen"; exit 1; }
echo "PASSED gnw_sm510"
